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
try {
  assert.equal((await send(sender.secret)).status,409);
  const receiver = await connect(recipient.id, recipient.secret);
  assert.equal((await receiver.receive()).op,'ready');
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
  console.log('PASS authenticated friend delivery, spoof rejection, CORS, offline and rate limit');
} finally { for (const ws of sockets) ws.close(); }
