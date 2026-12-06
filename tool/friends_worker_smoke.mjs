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
  method:'POST',headers:{Authorization:'Bearer '+secret,'Content-Type':'application/json',Origin:'https://brandonp2412.github.io'},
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
  const preflight = await fetch(endpoint.replace(/^ws/,'http')+recipient.id+'/invite',{method:'OPTIONS',headers:{Origin:'https://brandonp2412.github.io'}});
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
  console.log('PASS authenticated friend delivery, spoof rejection, CORS, offline, rate limit, online and disconnect presence');
} finally { for (const ws of sockets) ws.close(); }
