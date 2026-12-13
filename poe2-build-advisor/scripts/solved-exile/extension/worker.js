'use strict';
// 只接收本机一个短时签名请求，只向本次新建的编辑器标签发送固定操作。
const ORIGIN='http://127.0.0.1:38675';
const EDITOR='https://app.solvedexile.com/poe2';
const enc = new TextEncoder();
const bytes = t=>Uint8Array.from(atob(t),c=>c.charCodeAt(0));
let active=null;
const used=new Map();
async function authenticate(job,signature,url) {
  if(!job||!['check','inspect','refresh','reload'].includes(job.mode)||typeof job.nonce!=='string'||!/^[a-f0-9]{48}$/.test(job.nonce)) return false;
  if(url!==ORIGIN+'/run/'+job.nonce || !Number.isSafeInteger(job.time) || Math.abs(Date.now()-job.time)>60000) return false;
  if(typeof job.character!=='string'||!job.character.trim()||job.character.length>90||typeof signature!=='string') return false;
  const key=await crypto.subtle.importKey('spki',bytes(chrome.runtime.getManifest().key),{name:'RSASSA-PKCS1-v1_5',hash:'SHA-256'},false,['verify']);
  const valid=await crypto.subtle.verify('RSASSA-PKCS1-v1_5',key,bytes(signature),enc.encode(JSON.stringify(job)));
  for(const [id,t] of used) if(t<Date.now()-120000) used.delete(id);
  if(!valid||used.has(job.nonce)) return false;
  used.set(job.nonce,Date.now());return true;
}
chrome.runtime.onConnectExternal.addListener(port=>{
  const sender=port.sender;
  if(port.name!=='poe2-local-v1'||sender?.origin!==ORIGIN||sender.frameId!==0||!sender.tab?.id||
      !sender.url?.startsWith(ORIGIN+'/run/')) {port.disconnect();return;}
  let started=false,disconnected=false,controlTab=sender.tab.id,task=null;
  const send=m=>{if(!disconnected)try{port.postMessage(m)}catch{}};
  const clean=()=>{if(task){clearTimeout(task.expiry);try{task.page?.disconnect()}catch{};if(active===task)active=null;}};
  const finish=(msg)=>{if(task)task.done=true;send(msg);clean()};
  port.onDisconnect.addListener(()=>{disconnected=true;clean()});
  port.onMessage.addListener(async message=>{
    if(started) {
      if(message?.verifiedBackup===true && task?.pendingBackup && active===task && !task.done){
        task.pendingBackup=false;task.page.postMessage({verifiedBackup:true});return;
      }
      if(message?.ack===true && task?.done && task?.closable) {
        // 本机已成功写入并校验后，只关闭自己创建的标签。检查原始任务页仍然存活。
        if(task.pageId) await chrome.tabs.remove(task.pageId).catch(()=>{});
        if(!disconnected) await chrome.tabs.remove(controlTab).catch(()=>{});
        if(task.job.mode==='reload')chrome.runtime.reload();
      }
      return;
    }
    started=true;
    try {
      if(!(await authenticate(message?.job,message?.signature,sender.url))) {send({error:'INVALID'});return;}
      if(disconnected)return;
      if(active){send({error:'BUSY'});return;}
      task={job:message.job,send,finish,done:false,closable:false};
      active=task;
      if(task.job.mode==='reload'){task.closable=true;finish({reload:true});return;}
      if(task.job.mode==='check') {task.closable=true;finish({check:true,version:chrome.runtime.getManifest().version});return;}
      task.expiry=setTimeout(()=>{if(active===task)finish({error:'TIMEOUT'})},110000);
      send({stage:'connecting'});
      const tab=await chrome.tabs.create({url:EDITOR,active:true});
      if(disconnected||task.done)return;
      task.pageId=tab.id;
      send({stage:'opening'});
    } catch { finish({error:'CONTROL'}) }
  });
});
chrome.runtime.onConnect.addListener(page=>{
  const s=page.sender,t=active;
  if(!t||t.done||t.page||page.name!=='se-editor-v1'||s.frameId!==0||!s.tab?.id||s.tab.id!==t.pageId||
      !/^https:\/\/app\.solvedexile\.com\/poe2(?:\/|$|[?#])/.test(s.url)) {page.disconnect();return;}
  t.page=page;
  page.onDisconnect.addListener(()=>{if(t===active&&!t.done)t.finish({error:'NAVIGATION'})});
  page.onMessage.addListener(m=>{
    if(active!==t||t.done||!m)return;
    if(typeof m.backup==='string' && m.backup.length<5*1024*1024 && t.job.mode==='refresh' && t.job.backupAllowed && !t.backupSent && t.job.allowedTitles.includes(m.title)){
      t.pendingBackup=true;t.backupSent=true;t.send({backup:m.backup,level:m.level,title:m.title});return;
    }
    if(m.stage||m.note){t.send(m);return;}
    if(m.error){t.finish(m);return;}
    if(m.inspected && t.job.mode==='inspect'){t.closable=true;t.finish({inspected:true});return;}
    if(t.job.mode==='refresh'&&typeof m.code==='string'&&m.code.length<5*1024*1024){
      t.closable=true;t.finish({code:m.code,level:m.level,partial:!!m.partial,importNotice:m.importNotice,stats:m.stats||{},listedLevel:m.listedLevel});return;
    }
    t.finish({error:'INVALID_RESULT'});
  });
  page.postMessage({mode:t.job.mode,character:t.job.character,minLevel:t.job.minLevel,ascendancy:t.job.ascendancy,classLabels:t.job.classLabels,backupAllowed:t.job.backupAllowed,allowedTitles:t.job.allowedTitles,allowImportNotice:t.job.allowImportNotice===true});
});
