import {test} from 'node:test';
import assert from 'node:assert/strict';
import {createHash,generateKeyPairSync} from 'node:crypto';
import worker,{PushUser,PushRoom,PushBudget,DAILY_EVENT_LIMIT,sendPush} from './stone_banner_push_worker.js';
const secret='a'.repeat(64), actor=createHash('sha256').update(secret).digest('hex');
const target='b'.repeat(64), room='c'.repeat(32), token='device-token-1234567890';
function state(){
  const records=new Map();
  const storage={
    get:async k=>structuredClone(records.get(k)),
    put:async(k,v)=>{records.set(k,structuredClone(v));},
    delete:async k=>records.delete(k),
    transaction:async f=>f(storage),
  };
  return {storage};
}
const request=(path,body,auth=secret)=>new Request('https://test'+path,{
  method:'POST',headers:{Authorization:'Bearer '+auth},body:JSON.stringify(body)});
const calls=[];
const binding={idFromName:x=>x,get:id=>({fetch:async(url,init)=>{
  calls.push({id,path:new URL(url).pathname,body:JSON.parse(init.body)});
  return Response.json({accepted:true});
}})};
const limiter={limit:async()=>({success:true})};
const budgetBinding={idFromName:x=>x,get:()=>({fetch:async()=>Response.json({allowed:true})})};
const env={FCM_SERVICE_ACCOUNT:'{}',PUSH_ENABLED:'true',PUSH_USERS:binding,PUSH_ROOMS:binding,
  PUSH_RATE:limiter,PUSH_IP_RATE:limiter,PUSH_BUDGET:budgetBinding};
test('disabled and invalid requests never touch storage',async()=>{
  calls.length=0;
  assert.equal((await worker.fetch(request('/invite',{target,roomKey:room}),{})).status,503);
  assert.equal((await worker.fetch(request('/invite',{target,roomKey:room},'bad'),env)).status,403);
  assert.equal((await worker.fetch(request('/invite',{target:'bad',roomKey:room}),env)).status,400);
  assert.equal(calls.length,0);
});
test('identity is derived from bearer secret and no signalling binding exists',async()=>{
  calls.length=0;
  assert.equal((await worker.fetch(request('/invite',{target,roomKey:room,actor:target}),env)).status,200);
  assert.deepEqual(calls,[{id:target,path:'/deliver',body:{actor,event:'invite',roomKey:room}}]);
});
test('recipient opt-in and friend allowlist',async()=>{
  const s=state(), user=new PushUser(s,env);
  await user.fetch(request('/register',{token,friends:[actor]}));
  assert.equal((await (await user.fetch(request('/deliver',{event:'invite',actor:target,roomKey:room}))).json()).sent,false);
  assert.equal(await s.storage.get('recent'),undefined);
  await user.fetch(request('/unregister',{}));
  assert.equal(await s.storage.get('device'),undefined);
});
test('lobby membership, host-only start and deduplication',async()=>{
  calls.length=0;
  const lobby=new PushRoom(state(),env);
  const send=(path,id,host=actor)=>lobby.fetch(request(path,{actor:id,host,roomKey:room}));
  assert.equal((await send('/host',actor)).status,200);
  assert.equal((await send('/host',target)).status,403);
  assert.equal((await send('/join',target,'d'.repeat(64))).status,403);
  assert.equal((await send('/join',target)).status,200);
  assert.equal((await send('/join',target)).status,200);
  assert.equal((await send('/start',target)).status,403);
  assert.equal((await send('/start',actor)).status,200);
  assert.equal((await send('/start',actor)).status,200);
  assert.deepEqual(calls.map(x=>[x.id,x.body.event]),[[actor,'joined'],[target,'started']]);
});
test('FCM HTTP v1 transport signs OAuth assertion and caches token',async()=>{
  const {privateKey,publicKey}=generateKeyPairSync('rsa',{modulusLength:2048});
  const {verify}=await import('node:crypto');
  const credentials={FCM_SERVICE_ACCOUNT:JSON.stringify({project_id:'test-project',
    client_email:'test@test-project.iam.gserviceaccount.com',
    private_key:privateKey.export({format:'pem',type:'pkcs8'})})};
  let oauth=0,sends=0;
  const mock=async(url,init)=>{
    if(url.includes('oauth2')){
      oauth++;
      const jwt=init.body.get('assertion').split('.');
      assert(verify('RSA-SHA256',Buffer.from(jwt.slice(0,2).join('.')),publicKey,Buffer.from(jwt[2],'base64url')));
      return Response.json({access_token:'mock',expires_in:3600});
    }
    sends++;
    assert.equal(init.headers.Authorization,'Bearer mock');
    assert.equal(JSON.parse(init.body).message.data.roomKey,room);
    return Response.json({name:'sent'});
  };
  assert.equal(await sendPush(credentials,token,'invite',room,mock),'sent');
  assert.equal(await sendPush(credentials,token,'started',room,mock),'sent');
  assert.equal(oauth,1);
  assert.equal(sends,2);
});

test('UTC global notification budget stops at 2000 admitted events',async()=>{
  const s=state(), budget=new PushBudget(s);
  const day=Math.floor(Date.now()/86400000);
  await s.storage.put('budget',{day,count:DAILY_EVENT_LIMIT-1});
  assert.equal((await (await budget.fetch()).json()).allowed,true);
  assert.equal((await (await budget.fetch()).json()).allowed,false);
  await s.storage.put('budget',{day:day-1,count:DAILY_EVENT_LIMIT});
  assert.equal((await (await budget.fetch()).json()).allowed,true);
});
test('rate-limited requests never enter notification state',async()=>{
  calls.length=0;
  const e={...env,PUSH_RATE:{limit:async()=>({success:false})}};
  assert.equal((await worker.fetch(request('/invite',{target,roomKey:room}),e)).status,429);
  assert.equal(calls.length,0);
});
test('budget outage fails closed before touching notification state',async()=>{
  calls.length=0;
  const e={...env,PUSH_BUDGET:{idFromName:x=>x,get:()=>({fetch:async()=>{throw Error('offline');}})}};
  assert.equal((await worker.fetch(request('/invite',{target,roomKey:room}),e)).status,503);
  assert.equal(calls.length,0);
});
