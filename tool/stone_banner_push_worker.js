// Independent FCM service. Never import or bind the signalling Worker.
const ID = /^[a-f0-9]{64}$/;
const ROOM = /^[a-f0-9]{32}$/;
const TOKEN = /^[A-Za-z0-9_:-]{20,4096}$/;
const encoder = new TextEncoder();
const b64 = bytes => btoa(String.fromCharCode(...new Uint8Array(bytes)))
  .replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');
const encoded = value => b64(encoder.encode(JSON.stringify(value)));
const json = (body, status = 200) => Response.json(body, {status, headers:{
  'Cache-Control':'no-store',
  'Access-Control-Allow-Origin':'https://brandonp2412.github.io',
  'Access-Control-Allow-Methods':'POST, OPTIONS',
  'Access-Control-Allow-Headers':'Authorization, Content-Type',
}});
const denied = () => json({error:'Not authorized'},403);
async function identity(request) {
  const secret = request.headers.get('Authorization')?.replace(/^Bearer /,'');
  if (!ID.test(secret ?? '')) return null;
  return Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',encoder.encode(secret))),
    x => x.toString(16).padStart(2,'0')).join('');
}
// Per-isolate cache prevents repeated requests to the budget object after
// the global UTC daily cap is exhausted. This cannot stop inbound requests
// from counting toward the shared Cloudflare Worker allowance.
let closedUntil = 0;
export const DAILY_EVENT_LIMIT = 2000;
export class PushBudget {
  constructor(state){this.state=state;}
  async fetch(){
    const day=Math.floor(Date.now()/86400000);
    const allowed=await this.state.storage.transaction(async tx=>{
      const old=await tx.get('budget');
      const count=old?.day===day?old.count:0;
      if(count>=DAILY_EVENT_LIMIT)return false;
      await tx.put('budget',{day,count:count+1});
      return true;
    });
    return Response.json({allowed,until:(day+1)*86400000});
  }
}
async function admit(env,actor,request){
  if(Date.now()<closedUntil)return false;
  if(!env.PUSH_RATE || !env.PUSH_IP_RATE || !env.PUSH_BUDGET)return false;
  const ip=request.headers.get('CF-Connecting-IP')||'unknown';
  if(!(await env.PUSH_IP_RATE.limit({key:ip})).success)return false;
  if(!(await env.PUSH_RATE.limit({key:actor})).success)return false;
  const response=await env.PUSH_BUDGET.get(env.PUSH_BUDGET.idFromName('global')).fetch('https://internal/admit');
  if(!response.ok)return false;
  const result=await response.json();
  if(result.allowed!==true){
    if(Number.isFinite(result.until))closedUntil=result.until;
    return false;
  }
  return true;
}
let cachedAccess;
export async function accessToken(env, fetcher = fetch, now = Date.now()) {
  const account = JSON.parse(env.FCM_SERVICE_ACCOUNT);
  if (cachedAccess?.email === account.client_email && cachedAccess.until > now + 60000)
    return cachedAccess.token;
  const pem = account.private_key.replace(/-----[^-]+-----|\s/g,'');
  const key = await crypto.subtle.importKey('pkcs8', Uint8Array.from(atob(pem), c=>c.charCodeAt(0)),
    {name:'RSASSA-PKCS1-v1_5',hash:'SHA-256'},false,['sign']);
  const iat = Math.floor(now/1000);
  const jwt = encoded({alg:'RS256',typ:'JWT'}) + '.' + encoded({
    iss:account.client_email, scope:'https://www.googleapis.com/auth/firebase.messaging',
    aud:'https://oauth2.googleapis.com/token', iat, exp:iat+3600});
  const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5',key,encoder.encode(jwt));
  const response = await fetcher('https://oauth2.googleapis.com/token',{
    method:'POST', body:new URLSearchParams({
      grant_type:'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion:jwt+'.'+b64(sig)}),
  });
  if (!response.ok) throw Error('FCM authorization failed');
  const data = await response.json();
  if (typeof data.access_token !== 'string') throw Error('Invalid FCM authorization response');
  cachedAccess = {email:account.client_email,token:data.access_token,
    until:now+Math.min(Number(data.expires_in)||0,3600)*1000};
  return cachedAccess.token;
}
export async function sendPush(env, token, event, room, fetcher = fetch) {
  const account = JSON.parse(env.FCM_SERVICE_ACCOUNT);
  const title = {'invite':'Friend invitation','joined':'A player joined your lobby',
    'started':'Your lobby has started'}[event];
  if (!title || !ROOM.test(room) || !TOKEN.test(token)) return 'invalid';
  const access = await accessToken(env,fetcher);
  const result = await fetcher('https://fcm.googleapis.com/v1/projects/'+
    encodeURIComponent(account.project_id)+'/messages:send',{
      method:'POST',headers:{Authorization:'Bearer '+access,'Content-Type':'application/json'},
      body:JSON.stringify({message:{fid:token,notification:{title,body:'Open Stone & Banner'},
        data:{event,roomKey:room},android:{ttl:'120s',collapse_key:event}}}),
    });
  if (result.ok) return 'sent';
  // Only remove tokens explicitly identified as unregistered by FCM.
  const error = await result.json().catch(()=>null);
  return error?.error?.details?.some(x=>x.errorCode==='UNREGISTERED')?'expired':'failed';
}
export default {
  async fetch(request,env) {
    const origin = request.headers.get('Origin');
    if (origin && origin !== 'https://brandonp2412.github.io') return denied();
    if (request.method === 'OPTIONS') return new Response(null,{status:204,headers:json({}).headers});
    if (request.method !== 'POST') return json({error:'Method not allowed'},405);
    if (!env.FCM_SERVICE_ACCOUNT || env.PUSH_ENABLED !== 'true') return json({error:'Notifications disabled'},503);
    const actor = await identity(request);
    if (!actor) return denied();
    const url = new URL(request.url);
    let body;
    try {
      // Bound the actual stream, not only the untrusted Content-Length.
      const reader = request.body?.getReader();
      if (!reader) return json({error:'Missing body'},400);
      let size=0; const chunks=[];
      for (;;) {
        const {done,value}=await reader.read();
        if(done) break;
        size+=value.byteLength;
        if(size>16384){await reader.cancel();return json({error:'Payload too large'},413);}
        chunks.push(value);
      }
      body=JSON.parse(await new Blob(chunks).text());
    } catch {return json({error:'Invalid request'},400);}
    if (!body || typeof body!=='object') return json({error:'Invalid request'},400);
    const path=url.pathname;
    if(!['/register','/unregister','/invite','/host','/join','/start','/leave'].includes(path))
      return json({error:'Invalid request'},400);
    try {
      if(!await admit(env,actor,request))return json({error:'Notification budget exhausted'},429);
    } catch {return json({error:'Notifications unavailable'},503);}
    if(path==='/register'||path==='/unregister') {
      return env.PUSH_USERS.get(env.PUSH_USERS.idFromName(actor)).fetch('https://internal'+path,{
        method:'POST',body:JSON.stringify(body)});
    }
    if(path==='/invite' && ID.test(body.target??'') && body.target!==actor && ROOM.test(body.roomKey??'')) {
      return env.PUSH_USERS.get(env.PUSH_USERS.idFromName(body.target)).fetch('https://internal/deliver',{
        method:'POST',body:JSON.stringify({actor,event:'invite',roomKey:body.roomKey})});
    }
    if(['/host','/join','/start','/leave'].includes(path)&&ROOM.test(body.roomKey??'')) {
      return env.PUSH_ROOMS.get(env.PUSH_ROOMS.idFromName(body.roomKey)).fetch('https://internal'+path,{
        method:'POST',body:JSON.stringify({actor,roomKey:body.roomKey,host:body.host})});
    }
    return json({error:'Invalid request'},400);
  },
};
export class PushUser {
  constructor(state,env){this.state=state;this.env=env;}
  async fetch(request) {
    const path=new URL(request.url).pathname, body=await request.json();
    if(path==='/register'){
      if(!TOKEN.test(body.token??'') || !Array.isArray(body.friends) || body.friends.length>200 ||
        body.friends.some(x=>typeof x!=='string'||!ID.test(x))) return json({error:'Invalid registration'},400);
      await this.state.storage.put('device',{token:body.token,friends:[...new Set(body.friends)],
        until:Date.now()+30*86400000});
      return json({registered:true});
    }
    if(path==='/unregister'){
      await this.state.storage.delete('device');return json({registered:false});
    }
    if(path!=='/deliver') return json({error:'Not found'},404);
    const now=Date.now();
    const device=await this.state.storage.get('device');
    if(!device || device.until<now || (body.event==='invite'&&!device.friends.includes(body.actor)))
      return json({sent:false});
    // Per-recipient limit and deduplication, persisted before network I/O.
    const allowed=await this.state.storage.transaction(async tx=>{
      const recent=(await tx.get('recent')??[]).filter(x=>x.time>now-3600000);
      const key=body.event+':'+body.roomKey+(body.event==='joined'?':'+body.actor:'');
      if(recent.length>=12 || recent.some(x=>x.key===key))return false;
      await tx.put('recent',[...recent,{key,time:now}]);return true;
    });
    if(!allowed)return json({sent:false});
    try {
      const result=await sendPush(this.env,device.token,body.event,body.roomKey);
      if(result==='expired'){
        await this.state.storage.transaction(async tx=>{
          if((await tx.get('device'))?.token===device.token)await tx.delete('device');
        });
      }
      return json({sent:result==='sent'});
    }catch{return json({sent:false});}
  }
}
export class PushRoom {
  constructor(state,env){this.state=state;this.env=env;}
  async fetch(request){
    const path=new URL(request.url).pathname,{actor,roomKey,host}=await request.json();
    const now=Date.now();
    const targets=await this.state.storage.transaction(async tx=>{
      let room=await tx.get('room');
      if(room?.until<now)room=null;
      if(path==='/host'){
        if(room&&room.host!==actor)return null;
        if(!room)await tx.put('room',{host:actor,guests:[],started:false,until:now+4*3600000});
        return [];
      }
      if(!room)return null;
      if(path==='/join'){
        if(host!==room.host||actor===room.host||room.started)return null;
        if(room.guests.includes(actor)||room.guests.length>=5)return [];
        room.guests.push(actor);await tx.put('room',room);return [room.host];
      }
      if(path==='/leave'){
        if(actor===room.host){await tx.delete('room');return [];}
        room.guests=room.guests.filter(x=>x!==actor);await tx.put('room',room);return [];
      }
      if(path==='/start'){
        if(actor!==room.host)return null;
        if(room.started)return [];
        room.started=true;await tx.put('room',room);return room.guests;
      }
      return null;
    });
    if(targets===null)return denied();
    // No dependency on the signalling account or its Durable Objects.
    await Promise.allSettled(targets.map(target=>this.env.PUSH_USERS.get(
      this.env.PUSH_USERS.idFromName(target)).fetch('https://internal/deliver',{
        method:'POST',body:JSON.stringify({actor,event:path==='/join'?'joined':'started',roomKey})})));
    return json({accepted:true});
  }
}
