import assert from 'node:assert/strict';
import {randomBytes, createHash} from 'node:crypto';
const endpoint = process.env.FRIENDS_TEST_ENDPOINT ?? 'ws://127.0.0.1:8799/friends/';
const identity = () => {
  const secret = randomBytes(32).toString('hex');
  return {secret,id:createHash('sha256').update(secret).digest('hex')};
};
const sender = identity(), recipient = identity(), roomKey = randomBytes(16).toString('hex');
const sockets = [];
async function connect(id,secret) {
  const socket = new WebSocket(endpoint + id);
  sockets.push(socket);
  const events = [], waiters = [];
  socket.onmessage = ({data}) => {
    const message = JSON.parse(data);
    if (waiters.length) waiters.shift()(message);
    else events.push(message);
  };
  await new Promise((resolve,reject) => {socket.onopen = resolve; socket.onerror = reject;});
  socket.send(JSON.stringify({op:'auth',secret}));
  return {socket, receive: () => events.length ? Promise.resolve(events.shift()) :
    Promise.race([new Promise(resolve => waiters.push(resolve)),new Promise((_,reject) => {
      setTimeout(() => reject(new Error('message timeout')),8000).unref();
    })])};
}
const send = (secret, to=recipient.id) => fetch(endpoint.replace(/^ws/,'http') + to + '/invite',{
  method:'POST',headers:{Authorization:'Bearer '+secret,'Content-Type':'application/json',Origin:'https://sb.dickhq.nz'},
  body:JSON.stringify({name:'Host',roomKey,from:'spoofed'}),
});
const presence = (ids, secret=sender.secret, id=sender.id) =>
  fetch(endpoint.replace(/^ws/,'http') + id + '/presence', {
    method:'POST',headers:{Authorization:'Bearer '+secret,'Content-Type':'application/json'},
    body:JSON.stringify({ids}),
  });
const readPresence = async (...ids) => {
  const result = await presence(ids);
  assert.equal(result.status,200);
  return (await result.json()).presence;
};
try {
  assert.deepEqual(await readPresence(recipient.id), {[recipient.id]:false});
  assert.equal((await presence([recipient.id],recipient.secret)).status,403);
  assert.equal((await presence(['invalid'])).status,400);
  assert.equal((await send(sender.secret)).status,202);
  const receiver = await connect(recipient.id, recipient.secret);
  assert.equal((await receiver.receive()).op,'ready');
  const queued = await receiver.receive();
  assert.equal(queued.op,'invite'); assert.equal(queued.roomKey,roomKey);
  const another = identity();
  assert.deepEqual(await readPresence(recipient.id,another.id),
    {[recipient.id]:true,[another.id]:false});
  const fake = await connect(recipient.id, sender.secret);
  await new Promise(resolve => {fake.socket.onclose = resolve; if (fake.socket.readyState === WebSocket.CLOSED) resolve();});
  const preflight = await fetch(endpoint.replace(/^ws/,'http')+recipient.id+'/invite',{method:'OPTIONS',headers:{Origin:'https://sb.dickhq.nz'}});
  assert.equal(preflight.status,204);
  assert.equal(preflight.headers.get('access-control-allow-headers'),'Authorization, Content-Type');
  assert.equal((await send('invalid')).status,403);
  assert.equal((await send(sender.secret)).status,200);
  const message = await receiver.receive();
  assert.equal(message.op,'invite'); assert.equal(message.from,sender.id);
  assert.equal(message.name,'Host'); assert.equal(message.roomKey,roomKey);
  assert(message.expires > Date.now());
  for (let i=0;i<4;i++) assert.equal((await send(sender.secret)).status,200);
  assert.equal((await send(sender.secret)).status,429);
  const second = await connect(recipient.id, recipient.secret);
  assert.equal((await second.receive()).op,'ready');
  receiver.socket.close();
  assert.equal((await readPresence(recipient.id))[recipient.id],true);
  second.socket.close();
  for (let i=0;i<20;i++) {
    if (!(await readPresence(recipient.id))[recipient.id]) break;
    await new Promise(resolve => setTimeout(resolve,100));
  }
  assert.equal((await readPresence(recipient.id))[recipient.id],false);
  // Web Push registration: identity-checked, push-service allowlist only.
  const http = endpoint.replace(/^ws/,'http');
  const vapid = await fetch(http + 'vapid', {headers:{Origin:'https://sb.dickhq.nz'}});
  assert([200,503].includes(vapid.status));
  const subscriber = identity();
  const keys = {p256dh: Buffer.concat([Buffer.from([4]), randomBytes(64)]).toString('base64url'),
    auth: randomBytes(16).toString('base64url')};
  const register = (secret, subscription, id=subscriber.id) => fetch(http + id + '/push', {
    method:'POST', headers:{Authorization:'Bearer '+secret,'Content-Type':'application/json'},
    body:JSON.stringify({subscription})});
  assert.equal((await register(sender.secret, {endpoint:'https://web.push.apple.com/x', keys})).status,403);
  assert.equal((await register(subscriber.secret, {endpoint:'https://evil.example/x', keys})).status,400);
  // Desktop Chrome/Chromium subscriptions use jmt*.google.com endpoints.
  const chromium = await register(subscriber.secret, {endpoint:'https://jmt17.google.com/fcm/send/x', keys});
  assert.equal(chromium.status,200);
  const ok = await register(subscriber.secret, {endpoint:'https://web.push.apple.com/x', keys});
  assert.equal(ok.status,200); assert.equal((await ok.json()).devices,2);
  const removed = await fetch(http + subscriber.id + '/push', {method:'POST',
    headers:{Authorization:'Bearer '+subscriber.secret,'Content-Type':'application/json'},
    body:JSON.stringify({remove:true, endpoint:'https://web.push.apple.com/x'})});
  assert.equal((await removed.json()).devices,1);
  // A hidden app still gets the invite queued for when it comes back.
  const hidden = await connect(recipient.id, recipient.secret);
  assert.equal((await hidden.receive()).op,'ready');
  hidden.socket.send(JSON.stringify({op:'visibility',visible:false}));
  await new Promise(resolve => setTimeout(resolve,200));
  const hiddenKey = randomBytes(16).toString('hex');
  const queuedHidden = await fetch(http + recipient.id + '/invite',{method:'POST',
    headers:{Authorization:'Bearer '+another.secret,'Content-Type':'application/json'},
    body:JSON.stringify({name:'Later',roomKey:hiddenKey})});
  assert.equal(queuedHidden.status,202);
  assert.equal((await hidden.receive()).roomKey,hiddenKey);
  hidden.socket.send(JSON.stringify({op:'visibility',visible:true}));
  assert.equal((await hidden.receive()).roomKey,hiddenKey);
  hidden.socket.close();
  // Profile handoff: only the owner can make a link; it can be seen, then
  // taken once.
  const traveller = identity();
  const handoff = (secret, profile, id=traveller.id) => fetch(http + id + '/handoff', {
    method:'POST', headers:{Authorization:'Bearer '+secret,'Content-Type':'application/json'},
    body:JSON.stringify({profile})});
  const profile = {name:'Traveller', contacts:[{id:sender.id, name:'Host'}], recent:[]};
  assert.equal((await handoff(sender.secret, profile)).status,403);
  assert.equal((await handoff(traveller.secret, {contacts:[{id:'bad',name:'x'}]})).status,400);
  const made = await handoff(traveller.secret, profile);
  assert.equal(made.status,200);
  const {token} = await made.json();
  assert.match(token,/^[a-f0-9]{32}$/);
  const peek = await fetch(http + 'handoff/' + token, {headers:{Origin:'https://sb.dickhq.nz'}});
  assert.equal(peek.status,200);
  assert.deepEqual(await peek.json().then(p => [p.id,p.name,p.friends]), [traveller.id,'Traveller',1]);
  const claim = await fetch(http + 'handoff/' + token, {method:'POST'});
  assert.equal(claim.status,200);
  const claimed = await claim.json();
  assert.equal(claimed.secret,traveller.secret); assert.deepEqual(claimed.profile,profile);
  assert.equal((await fetch(http + 'handoff/' + token, {method:'POST'})).status,404);
  assert.equal((await fetch(http + 'handoff/' + token)).status,404);
  assert.equal((await fetch(http + 'handoff/' + randomBytes(16).toString('hex'))).status,404);
  // Encrypted backups: owner only, opaque to the Worker.
  const backup = (secret, body, id=traveller.id, path='/backup') => fetch(http + id + path, {
    method:'POST', headers:{Authorization:'Bearer '+secret,'Content-Type':'application/json'},
    body:JSON.stringify(body)});
  assert.equal((await backup(traveller.secret, {}, traveller.id, '/restore')).status,404);
  const data = randomBytes(80).toString('base64url');
  assert.equal((await backup(sender.secret, {data})).status,403);
  assert.equal((await backup(traveller.secret, {data:'not base64!'})).status,400);
  assert.equal((await backup(traveller.secret, {data})).status,200);
  assert.equal((await backup(sender.secret, {}, traveller.id, '/restore')).status,403);
  const restored = await backup(traveller.secret, {}, traveller.id, '/restore');
  assert.equal(restored.status,200); assert.equal((await restored.json()).data,data);
  console.log('PASS authenticated friend delivery, spoof rejection, CORS, offline, rate limit, online and disconnect presence, push registration, hidden-app queueing, single-use profile handoff, encrypted backup');
} finally { for (const ws of sockets) ws.close(); }
