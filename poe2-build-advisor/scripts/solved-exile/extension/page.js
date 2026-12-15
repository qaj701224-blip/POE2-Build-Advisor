'use strict';
// 静态内容脚本。未经后台确认这个标签由本次请求新建时，立即断开，不读页面。
(()=>{
  if(window!==top || location.origin!=='https://app.solvedexile.com' || !/^\/poe2(?:\/|$)/.test(location.pathname))return;
  const port=chrome.runtime.connect({name:'se-editor-v1'});
  let live=true,initiated=false,lastStage='opening',timer,partial=false;
  port.onDisconnect.addListener(()=>{live=false;clearTimeout(timer);removeEventListener('pointerdown',onTouch,true);removeEventListener('keydown',onTouch,true)});
  let allowDiscard=false,verifiedBackup=false,backupTitle='',usedBackup=false,intervened=false;
  let saveTitle='',saving=null;
  const onTouch=e=>{if(e.isTrusted&&!intervened){intervened=true;emit({touched:true})}};
  const emit=m=>{if(live)port.postMessage(m)};
  const norm=t=>String(t??'').replace(/\s+/g,' ').trim();
  const text=e=>norm(e?.innerText);
  const visible=e=>!!e?.isConnected && !!e.getClientRects().length && getComputedStyle(e).visibility!=='hidden' && !e.closest('[hidden],[inert],[aria-hidden="true"]');
  const select=(s,root=document)=>[...root.querySelectorAll(s)].filter(visible);
  const controls='button,[role=button],[role=tab],[role=option],[role=menuitem],summary';
  const labels=e=>[e.getAttribute('aria-label'),e.title,e.innerText].filter(Boolean).map(norm);
  const matches=(e,r)=>labels(e).some(t=>r.test(t));
  const all=(re,root)=>select(controls,root).filter(e=>matches(e,re));
  const find=(re,root)=>all(re,root)[0];
  const head=/^(?:Builds|构筑|构建)(?:\s*[：:]\s*.*)?$/i;
  const input=/^(?:Import|导入)$/i;
  const poe2=/^Path of Exile 2$/i;
  const auth=/^(?:Sign in with Path of Exile|Log in with Path of Exile|使用\s*Path of Exile\s*登录|登录\s*Path of Exile)$/i;
  const newImport=/^(?:Import as (?:a )?new build|Import character|Open as (?:a )?new build|Load character|Import selected character|Open character|导入为新构筑|导入为新构建|导入角色|打开角色|以新构筑打开|导入选中角色|导入此角色)$/i;
  const share=/^(?:Share build|Share|分享构筑|分享构建|分享)$/i;
  const more=/^(?:More export options|更多导出选项)$/i;
  const showCode=/^(?:Show code|Show build code|显示代码|显示构筑代码)$/i;
  const importReady=()=>!!find(poe2)&&!!find(input)&&!find(/^(?:New folder|新建文件夹|回收站|Trash)$/i);
  const gate=()=>/\/(?:login|oauth|authorize)(?:\/|$)/i.test(location.pathname) ||
    /^(?:Just a moment|Attention Required)/i.test(document.title) ||
    !!document.querySelector('iframe[src*="challenges.cloudflare.com"]');
  const stop=reason=>{throw new Error(reason)};
  const stage=s=>{lastStage=s;emit({stage:s})};
  let dialogInfo={};
  function savePromptName(words){
    const body=norm(words.replace(/[\u200b-\u200f\ufeff]/g,'')).replace(/^(?:未保存的更改\s*)+/,'')
      .replace(/(?:\s*(?:取消|放弃|保存后加载)){3}$/, '').trim();
    const m=body.match(/^[“"「‘'＂『](.+?)[”"」’'＂』]\s*有未保存的更改[。.！!]\s*加载另一个构筑将丢失这些更改[。.！!]?$/);
    return m?norm(m[1]):'';
  }
  // 仅在本次工具栏同步、校验过原构筑后处理单个同名确认框。绝不改变角色选择。
  let lastPrompt='',syncJob=null,approvedDialog=null,overwriteDone=false,keepDone=false;
  function syncDialog(dialog){
    if(!syncJob||!verifiedBackup||!live||intervened||dialog.getAttribute('role')!=='alertdialog')return false;
    if(dialog===approvedDialog&&text(dialog)===lastPrompt)return true;
    if(select('input,textarea,[contenteditable=true],a,form',dialog).length)return false;
    const name=syncJob.character,buttons=select(controls,dialog),fields=select('select',dialog);
    const ps=select('p',dialog);
    if(buttons.length!==2||ps.length!==1||buttons.some(b=>b.tagName!=='BUTTON'||b.disabled||b.getAttribute('aria-disabled')==='true'))return false;
    const exact=(a,b)=>text(buttons[0])===a&&text(buttons[1])===b;
    const question=text(ps[0]);
    let step;
    if(!overwriteDone&&syncJob.confirmSync===true&&lastStage==='syncing'&&
      (dialog.closest('[data-testid="desk-character-sync-confirm"]')||dialog.querySelector('[data-testid="desk-character-sync-confirm"]'))&&buttons[1].matches('[data-testid="confirm-dialog-ok"]')&&
      ((question==='使用 '+name+' 最新的装备、技能和天赋树覆盖当前角色？'&&exact('取消','覆盖并同步'))||
       (question==='Overwrite current character with the latest items, skills, and passive tree for '+name+'?'&&exact('Cancel','Overwrite & sync')))){
      if(fields.length>1||fields.some(f=>!f.matches('[data-testid="desk-character-sync-select"]')||f.value!==name))return false;
      overwriteDone=true;step='syncConfirmed';
    }else if(overwriteDone&&!keepDone&&syncJob.keepSyncConfigs===true&&lastStage==='syncConfirmed'&&!fields.length&&
      ((question==='同步 '+name+'：保留你的配置吗？'&&exact('重置为默认值','保留配置'))||
       (question==='Sync '+name+': keep your configs?'&&exact('Reset to defaults','Keep configs')))){
      keepDone=true;step='configsKept';
    }else return false;
    approvedDialog=dialog;lastPrompt=text(dialog);
    stage(step);buttons[1].click();return true;
  }
  function guard(importNavigation=false){
    if(!live)stop('CANCELLED');
    if(gate())stop('AUTH');
    const alerts=select('[role=alert],[role=alertdialog],[role=dialog]').map(text).join(' ');
    if(/rate limit|too many requests|请求过于频繁|请求过多|频率限制/i.test(alerts))stop('RATE');
    // “我的构筑”面板会在列表行显示“未保存的更改”，那只是文件状态。
    const destructive=/^(?:(?:Yes,? )?(?:Discard(?: changes| and continue)?|Overwrite(?: this build)?|Replace(?: current build)?|Don't save)|(?:确认|确定|仍要|继续)?(?:丢弃|放弃)(?:并继续|更改|修改|变更|未保存的更改)?|(?:确认|确定|仍要|继续)?(?:覆盖|替换)(?:当前|已有|原有)?(?:构筑|构建|存档)?|不保存并继续)$/i;
    const dialogs=select('[role=alertdialog],[role=dialog],dialog');
    for(const dialog of dialogs){
      if(find(destructive,dialog)||/are you sure.{0,32}(?:discard|overwrite|replace)|(?:是否|确定要|确认要|将会)(?:.{0,20})(?:覆盖|丢弃|放弃更改)|未保存的更改将(?:会)?丢失|unsaved changes will be lost/i.test(text(dialog))){
        const title=backupTitle, words=text(dialog);
        const titles=title&&['“'+title+'”','"'+title+'"','「'+title+'」','‘'+title+'’',"'"+title+"'"].some(t=>words.includes(t));
        const discard=all(/^(?:放弃|Discard)$/i,dialog);
        // 只处理用户指定的中文三按钮提示，标题取自签名请求，不能由页面提供。
        if(saveTitle&&dialog.getAttribute('role')==='alertdialog'&&lastStage==='importing'&&
           !intervened&&!usedBackup&&live&&(!backupTitle||(backupTitle===saveTitle&&verifiedBackup))){
          const save=all(/^保存后加载$/,dialog);
          // 按钮在 DOM 中的次序可能与画面不同，分别检查正文和控件。
          if(savePromptName(words)===saveTitle&&save.length===1&&text(save[0])==='保存后加载'&&
             discard.length===1&&all(/^取消$/,dialog).length===1&&select(controls,dialog).length===3&&
             select('[role=alertdialog]').length===1&&!select('input,textarea,select,[contenteditable=true]',dialog).length&&
             !save[0].closest('a,form[action]')&&!save[0].disabled&&save[0].getAttribute('aria-disabled')!=='true'){
            saving=dialog;usedBackup=true;stage('saveAndLoad');save[0].click();continue;
          }
        }
        if(dialog===saving&&lastStage==='saveAndLoad'&&!intervened)continue;
        const correctPrompt=dialog.getAttribute('role')==='alertdialog' && titles &&
          /未保存的更改|unsaved changes/i.test(words) && /加载另一个构筑将丢失这些更改|loading another build|lose these changes/i.test(words) &&
          !!find(/^(?:保存后加载|Save (?:and|&) load)$/i,dialog) && !!find(/^(?:取消|Cancel)$/i,dialog) &&
          discard.length===1 && select(controls,dialog).length===3 && !discard[0].disabled && !discard[0].closest('a,form');
        if(lastStage==='importing' && correctPrompt && verifiedBackup && allowDiscard && !intervened && !usedBackup && live) {
          usedBackup=true;stage('priorSecured');discard[0].click();continue;
        }
        // 只报告匹配类别，不传出弹窗正文、构筑名或账号。
        const actions=all(destructive,dialog),tabs=all(input,dialog);
        const info={
          saveConfigured:!!saveTitle, exactName:!!saveTitle&&savePromptName(words)===saveTitle,
          nameLength:savePromptName(words).length,containsName:!!saveTitle&&words.includes(saveTitle),
          sameWarning:/加载另一个构筑将丢失这些更改/.test(words),alertCount:select('[role=alertdialog]').length,
          buttonCount:select(controls,dialog).length,editFields:select('input,textarea,select,[contenteditable=true]',dialog).length,
          saveBlocked:!!find(/^保存后加载$/,dialog)?.closest('a,form[action]'),wordLength:words.length,
          listPanel:!!find(/^(?:New folder|新建文件夹|Trash|回收站)$/i,dialog),
          importCount:tabs.length,actionCount:actions.length,
          discardOnly:actions.length>0&&actions.every(b=>/^(?:放弃|丢弃|Discard)(?:更改|修改|变更| changes)?$/i.test(text(b))),
          cancelAction:!!find(/^(?:取消|Cancel|保存后加载|Save (?:and|&) load)$/i,dialog),
          warningText:/are you sure|是否|确定要|确认要|将会|丢失|will be lost|lose these changes|overwrite|replace|覆盖|替换/i.test(words)
        };
        // 只准离开文件列表。读取和点击时各核验一次，后续操作不继承例外。
        const tab=tabs[0];
        if(lastStage==='builds'&&importNavigation&&dialogs.length===1&&dialog.getAttribute('role')==='dialog'&&
           info.listPanel&&info.discardOnly&&!info.cancelAction&&!info.warningText&&
           (actions.length>1||(find(/^(?:New folder|新建文件夹)$/i,dialog)&&find(/^(?:Trash|回收站)$/i,dialog)))&&
           tabs.length===1&&all(input).length===1&&find(poe2,dialog)&&
           input.test(text(tab))&&!matches(tab,destructive)&&!tab.closest('a,form')&&
           (importNavigation===true||importNavigation===tab))continue;
        dialogInfo=info;
        stop('OVERWRITE');
      }
    }
    if(/sign in again|session (?:has )?expired|重新登录|登录已过期|登录状态已失效/i.test(alerts)) stop('AUTH');
  }
  const pause=ms=>new Promise(resolve=>{timer=setTimeout(resolve,ms)});
  async function until(fn,limit,err,importNavigation=false) {
    const end=Date.now()+limit;
    do {guard(importNavigation); const v=fn();if(v)return v;await pause(240)} while(Date.now()<end);
    stop(err);
  }
  function tap(b,importNavigation=false) {
    guard(importNavigation?b:false);
    if(!visible(b)||b.disabled||b.getAttribute('aria-disabled')==='true')stop('DISABLED');
    if(b.closest('a[href],form[action]')||matches(b,auth)||matches(b,/^(?:Save|Delete|Replace|Overwrite|Log in|Sign in|Copy link|保存|删除|发布|替换|覆盖|登录|复制链接|添加到此构筑)(?:\b|$)/i))stop('UNSAFE_BUTTON');
    b.scrollIntoView({block:'nearest',inline:'nearest'});b.click();
  }
  function levelOf(label) {
    const m=norm(label).match(/(?:Lv\.?|Level|等级|级别)\s*(\d{1,3})(?!\d)|(?:^|\s)(\d{1,3})\s*级/i);
    return m?Number(m[1]||m[2]):0;
  }
  let classLabels=[];
  // 匹配完整职业字段，避免把角色名或职业名称的一部分误判成升华。
  const hasClass=t=>{
    const words=norm(t).toLowerCase();
    return classLabels.some(label=>{
      let i=words.indexOf(label);
      while(i!==-1){
        const adjacent=(words[i-1]||'')+(words[i+label.length]||'');
        if(!/[\p{L}\p{N}_]/u.test(adjacent))return true;
        i=words.indexOf(label,i+1);
      }
      return false;
    });
  };
  function getEditor() {
    const e=select('button,[role=button]').find(a=>hasClass(text(a))&&levelOf(text(a))>0&&text(a).length<55&&!a.closest('[role=dialog]'));
    return e?levelOf(text(e)):0;
  }
  function accountPane(){
    const p=find(poe2);if(!p)return null;
    for(let a=p.parentElement;a&&a!==document.body;a=a.parentElement){
      if(find(/^Path of Exile 1$/i,a) && (find(input,a)||find(/^(?:Paste a build|粘贴构筑|Bring in your builds folder|导入你的构筑文件夹)$/i,a)))return a;
    }
    return p.closest('[role=dialog],dialog')||document.body;
  }
  function target(name){
    if(!importReady())return null;
    const pane=accountPane();if(!pane)return null;
    const found=new Set();
    // 要求角色名是完整文本，排除同名前缀、配装名称和其他列表。
    for(const el of select('button,span,div,td,strong,b,p,small,h2,h3,h4,li,label,[role=option],[role=row]',pane)){
      if(el.children.length>10 || !el.textContent.includes(name))continue;
      const exact=[...el.childNodes].some(n=>n.nodeType===Node.TEXT_NODE && norm(n.nodeValue)===name) || (el.children.length===0&&text(el)===name);
      if(!exact)continue;
      let row=el.closest('button,[role=button],[role=option],[role=row],tr,li,[tabindex="0"]');
      if(!row || row===pane || !pane.contains(row)){
        for(let a=el;a&&a!==pane;a=a.parentElement){
          if(text(a).length>220)break;
          if((hasClass(text(a))&&levelOf(text(a))) || find(newImport,a)){row=a;break}
        }
      }
      if(!row||row===pane||!pane.contains(row)||text(row).length>380||row.closest('a[href]'))continue;
      found.add(row);
    }
    if(found.size>1)stop('AMBIGUOUS');
    if(found.size===1)return [...found][0];
    return null;
  }
  function detail(name) {
    if(gate())return {};
    const pane=accountPane()||document;
    const tags={...dialogInfo};
    for(const [key,re] of Object.entries({builds:head,import:input,poe2,auth,newImport,share,more,showCode,confirm:/^(?:OK|确定|确认|Got it)$/i,refresh:/refresh character|re-?import|刷新角色|重新导入/i,choose:/^(?:Select character|选择角色|选择联赛|Select league)$/i})){
      if(find(re))tags[key]=true;
    }
    tags.inPane=importReady();tags.targetVisible=(pane.innerText||'').includes(name);
    tags.targetExact=select('button,span,strong,div,td,[role=option]',pane).some(e=>text(e)===name);
    tags.editorLevel=getEditor();tags.dialogs=select('[role=dialog],dialog').length;
    const cells=select('button,span,strong,b,div,td,li,[role=option]',pane).filter(e=>e.children.length<4&&norm(e.textContent)===name);
    if(cells.length){
      const cell=cells.at(-1);
      tags.buttonAncestor=!!cell.closest('button,[role=button],[role=option]');
      tags.rowAncestor=!!cell.closest('[role=row],li,tr');tags.linkAncestor=!!cell.closest('a');
      tags.targetRows=cells.length;
      tags.knownClass=hasClass(text(cell.parentElement))||hasClass(text(cell.parentElement?.parentElement));
    }
    tags.myBuildList=!!find(/^(?:New folder|新建文件夹|Trash|回收站)$/i);
    tags.notCounted=/未计入数值|not counted/i.test(document.body.innerText);
    const alert=select('[role=alertdialog]')[0];if(alert){tags.unsaved=/未保存的更改|unsaved changes/i.test(text(alert));tags.discard=!!find(/^(?:放弃|discard)$/i,alert);tags.saveLoad=!!find(/^(?:保存后加载|Save (?:and|&) load)$/i,alert);tags.sameTitle=!!backupTitle&&text(alert).includes(backupTitle)}
    tags.backedUp=verifiedBackup;tags.userInteracted=intervened;
    tags.controllers=select(controls,pane).length;
    return tags;
  }
  function stats(){
    const panel=(document.body.innerText||'').split(/\r?\n/).map(norm).filter(Boolean).slice(0,230);
    const out={};
    const keys={life:['Life','生命'],mana:['Mana','魔力'],spirit:['Spirit','精魂'],es:['Energy shield','Energy Shield','能量护盾'],fire:['Fire','火焰','火焰抗性'],cold:['Cold','冰霜','冰冷','冰霜抗性','冰冷抗性'],lightning:['Lightning','闪电','闪电抗性'],chaos:['Chaos','混沌','混沌抗性'],armour:['Armour','护甲'],evasion:['Evasion rating','闪避值'],str:['Strength','力量'],dex:['Dexterity','敏捷'],int:['Intelligence','智慧'],lifeRegen:['Life regen','生命再生','生命秒回'],manaRegen:['Mana regen','魔力再生','魔力秒回']};
    for(const [key,terms] of Object.entries(keys)) {
      // 侧栏里“最大承受伤害”和“抗性”重用了火焰等标签，只取带百分号的抗性行。
      const isRes=['fire','cold','lightning','chaos'].includes(key);
      const i=panel.findIndex((t,n)=>terms.includes(t)&&(!isRes||/%$/.test(panel[n+1]||'')));
      if(i<0||!/^[-+−]?[\d,.]+%?$/.test(panel[i+1]||''))continue;
      out[key]=panel[i+1];
      if(panel[i+2]==='/' && /^[\d,.]+%?$/.test(panel[i+3]||''))out[key]+='/'+panel[i+3];
    }return out;
  }

  const buildTitle=()=>{const b=find(head);return b?labels(b).map(t=>t.replace(/^(?:Builds|构筑|构建)\s*[：:]?\s*/i,'')).find(Boolean)||'':''};
  function readCode(){
    const v=select('textarea[readonly]').filter(t=>t.closest('[role=dialog],dialog')).map(t=>t.value.trim()).filter(s=>s.length>=120&&s.length<5*1024*1024&&/^[A-Za-z0-9+/_-]+=*$/.test(s));
    if(v.length===1)return v[0];
  }
  async function exportCode(close,direct=false){
    tap(await until(()=>find(share),4500,'SHARE'));
    await until(()=>find(more)||find(showCode)||readCode(),5500,'SHARE');
    const expanded=find(more);
    if(!readCode()&&!find(showCode)&&expanded?.getAttribute('aria-expanded')!=='true')tap(expanded);
    if(direct){
      const xml=/^(?:下载|Download)\s*\.xml$/i;
      const button=await until(()=>find(xml)||find(showCode)||readCode(),5000,'EXPORT');
      if(typeof button!=='string'&&matches(button,xml)){
        const box=button.closest('[role=dialog],dialog');
        if(!box||!find(more,box)||all(xml).length!==1||!xml.test(text(button))||intervened)stop('EXPORT');
        tap(button);
        if(close){
          await pause(450);
          if(visible(box))tap(await until(()=>find(/^(?:关闭|Close)$/i,box),3500,'SHARE'));
          await until(()=>!visible(box),3000,'SHARE');
        }
        return null;
      }
    }
    const start=await until(()=>readCode()||find(showCode),5000,'EXPORT');
    if(typeof start!=='string')tap(start);
    const code=await until(readCode,9000,'CODE');
    if(close){
      const box=select('textarea[readonly]').find(e=>e.value.trim()===code)?.closest('[role=dialog],dialog');
      if(!box)stop('SHARE');
      tap(await until(()=>find(/^(?:关闭|Close)$/i,box),3500,'SHARE'));
      await until(()=>!visible(box),3000,'SHARE');
    }
    return code;
  }
  function syncButton(job){
    if(intervened||buildTitle()!==job.syncTitle||getEditor()<job.minLevel)stop('SYNC_TARGET');
    if(select('[role=dialog],[role=alertdialog],dialog').length)stop('OVERWRITE');
    const hits=select('button').filter(b=>['同步 ','Sync '].some(prefix=>
      b.getAttribute('aria-label')===prefix+job.character));
    if(hits.length!==1||hits[0].closest('a,form'))stop('SYNC_TARGET');
    return hits[0];
  }
  const syncSuccess=(body,name)=>body.split('\n').some(line=>{
    const value=norm(line);
    return ['已同步 '+name,'Synced '+name].some(s=>value===s||value.startsWith(s+'：')||value.startsWith(s+' — '));
  });
  async function syncCurrent(job){
    await pause(1200);
    syncButton(job);
    if(!job.resume){
      stage('identified');
      await savePrior(job);
      return;
    }
    const current=stats();
    if(job.resume.level!==getEditor()||!job.resume.stats||!current.life||
      Object.entries(job.resume.stats).some(([key,value])=>current[key]!==value))stop('CHANGED');
    verifiedBackup=true;backupTitle=job.syncTitle;stage('secured');
    const button=syncButton(job);
    if(!verifiedBackup)stop('BACKUP');
    const before=getEditor();
    if(syncSuccess(document.body.innerText,job.character))stop('NO_CONFIRMATION');
    syncJob=job;
    stage('syncing');
    tap(button);
    await finishImport(job,before,null,null,true);
  }
  async function savePrior(job){
    // 在本次专用标签页中核对旧构筑。只允许处理用户指定的标题和职业。
    await pause(1100);
    const title=buildTitle(),lv=getEditor();
    if((job.syncTitle?job.syncTitle!==title:!job.allowedTitles.includes(title)) || !lv || lv<job.minLevel)return;
    backupTitle=title;
    stage('backup');
    const code=await exportCode(true,!!job.syncTitle);
    if(buildTitle()!==title||getEditor()!==lv||intervened)stop('CHANGED');
    emit({backup:code,download:code===null,level:lv,title,stats:stats()});
    if(job.syncTitle)return;
    await until(()=>verifiedBackup,18000,'BACKUP');
    if(buildTitle()!==title||getEditor()!==lv||intervened)stop('CHANGED');
    stage('secured');
  }
  async function refreshList() {
    const pane=accountPane();if(!pane)return;
    const labelsRx=/^(?:刷新(?:角色|列表|角色列表)?|重新加载角色|更新角色列表|Refresh(?: characters?| (?:character )?list)?|Reload characters?)$/i;
    let button=all(labelsRx,pane).find(e=>!(e.closest('a,form')));
    if(!button){
      const stamp=select('span,time,small,div',pane).find(e=>e.children.length===0 && /^(?:更新于\s*|Updated\s+|Last updated\s+)/i.test(text(e))&&text(e).length<55);
      if(stamp){
        const near=select('button',stamp.parentElement).filter(e=>e.querySelector('svg')&&!text(e)&&!e.closest('a,form'));
        if(near.length===1&&(!labels(near[0]).length||labels(near[0]).some(v=>/刷新|更新|refresh|reload/i.test(v))))button=near[0];
      }
    }
    if(!button||button.disabled||button.getAttribute('aria-disabled')==='true'){stage('listCurrent');return;}
    stage('listRefresh');tap(button);await pause(1300);
    await until(()=>{if(/请求过多|请求过于频繁|too many requests|rate limit/i.test(text(pane)))stop('RATE');
      return !select('[aria-busy=true],[role=progressbar]',pane).length && !/更新中[.…]|Refreshing\.\.\./i.test(text(pane));
    },11000,'LIST');
    await pause(400);stage('listReady');
  }
  async function run(job) {
    if(!['inspect','refresh'].includes(job.mode)||!Array.isArray(job.classLabels))stop('CONFIG');
    classLabels=job.classLabels.map(l=>norm(l).toLowerCase()).filter(Boolean);
    if(!classLabels.length)stop('CONFIG');
    stage('editor');
    await until(()=>find(head)||find(/^(?:IMPORT MY CHARACTER|导入我的角色)$/i),22000,'EDITOR');
    await pause(650);
    const start=find(/^(?:IMPORT MY CHARACTER|导入我的角色)$/i);
    if(start) {
      const close=find(/^(?:Close|关闭)$/i,start.closest('[role=dialog],dialog')||document);
      if(!close)stop('WELCOME');tap(close);await pause(420);
    }
    if(job.mode==='refresh'&&job.syncTitle)return syncCurrent(job);
    saveTitle=job.mode==='refresh'&&job.saveTitle&&job.allowedTitles.includes(job.saveTitle)?job.saveTitle:'';
    allowDiscard=!saveTitle&&job.mode==='refresh'&&job.backupAllowed===true&&Array.isArray(job.allowedTitles);
    if(allowDiscard||saveTitle)await savePrior(job);
    const before=getEditor();
    stage('builds');
    if(!find(input))tap(await until(()=>find(head),5000,'BUILDS'));
    const tab=await until(()=>find(input),6500,'IMPORT',true);
    if(tab.getAttribute('aria-selected')!=='true'||!importReady())tap(tab,true);
    await pause(400);
    const game=await until(()=>importReady()&&find(poe2),6500,'GAME');
    if(game.getAttribute('aria-selected')!=='true' && game.getAttribute('aria-pressed')!=='true')tap(game);
    stage('characters');
    await pause(850);
    if(job.mode==='refresh'&&!find(auth))await refreshList();
    let firstLogin=0;
    const row=await until(()=>{
      const r=target(job.character);if(r)return r;
      if(find(auth)||/使用\s*Path of Exile\s*登录|Sign in with Path of Exile/i.test(document.body.innerText)){
        if(!firstLogin)firstLogin=Date.now();
        if(Date.now()-firstLogin>2000)stop('LOGIN');
      } else firstLogin=0;
      return false;
    },17000,'NO_CHARACTER');
    const rowText=text(row), expectedLevel=levelOf(rowText);
    if(expectedLevel&&expectedLevel<job.minLevel)stop('LEVEL');
    if(!hasClass(rowText.replace(job.character,'')))stop('WRONG_CLASS');
    stage('identified');
    if(job.mode==='inspect'){emit({inspected:true});return}
    const inner=find(newImport,row)||find(/^(?:Open|Import|打开|导入|选择|Select)$/i,row);
    const hit=inner || (row.matches('button,[role=button],[role=option],[tabindex="0"],tr[tabindex]')||getComputedStyle(row).cursor==='pointer'?row:null);
    if(!hit)stop('TARGET_LAYOUT');
    const oldTitle=text(find(head));
    if(verifiedBackup&&intervened)stop('CHANGED');
    stage('importing');tap(hit);
    await finishImport(job,before,oldTitle,expectedLevel,false);
  }
  async function finishImport(job,before,oldTitle,expectedLevel,direct){
    let clickedAgain=false,ack=false,finishedAt=0,confirmed=false,level=0,importNotice='';
    if(!direct)await pause(680);
    await until(()=>{
      if(direct&&intervened)stop('CHANGED');
      if(direct){
        const dialogs=select('[role=alertdialog],[role=dialog],dialog');
        if(dialogs.length===1&&syncDialog(dialogs[0]))return false;
      }
      if(saving&&visible(saving))return false;
      if(saving&&select('[role=alertdialog],dialog,[role=dialog]').some(d=>find(/^(?:保存|另存为|Save|Save as|替换|覆盖|Replace|Overwrite)$/i,d)))stop('OVERWRITE');
      const body=document.body.innerText;
      if(direct){
        if(/同步失败|同步失敗|sync failed|failed to sync|sync is rate-limited/i.test(body))stop('IMPORT_FAILED');
        if(syncSuccess(body,job.character))confirmed=true;
      }
      if(/could not be imported|failed to import|error importing|导入失败|无法导入此构筑|计算服务器无法|server could not be reached/i.test(body))stop('IMPORT_FAILED');
      if(/已导入[,\s，]*但缺少部分内容|imported.{0,30}(?:missing|skipped|incomplete|not counted|with issues|omitted|couldn.t)/i.test(body)){
        if(!ack){
          const dialogs=select('[role=alertdialog],[role=dialog],dialog');
          if(dialogs.length!==1||intervened)stop('PARTIAL');
          const box=dialogs[0],notice=text(box);
          const ok=all(/^(?:OK|确定|Got it|Okay|Understood|知道了)$/i,box);
          const result=/已导入[,\s，]*但缺少部分内容|imported.{0,30}(?:missing|skipped|incomplete|not counted|with issues|omitted|couldn.t)/i;
          const unsafe=/保存|放弃|覆盖|替换|删除|取消|登录|授权|是否|继续操作|discard|overwrite|replace|delete|cancel|\bsave\b|sign in|log in|authorize|are you sure/i;
          if(!result.test(notice)||unsafe.test(notice)||find(unsafe,box)||ok.length!==1||
             !/^(?:OK|确定|Got it|Okay|Understood|知道了)$/i.test(text(ok[0]))||
             ok[0].closest('a,form')||select('input,textarea,select,[contenteditable=true]',box).length)stop('PARTIAL');
          partial=/\b22820\b/.test(notice);
          const known=partial&&/有\s*1\s*个部分|\b1 (?:part|thing|item|entry|passive)\b/i.test(notice);
          if(!known&&job.allowImportNotice!==true)stop('PARTIAL');
          importNotice=notice.slice(0,1500);
          ack=box;confirmed=true;tap(ok[0]);stage(known?'relic':'notice');
        }else if(!visible(ack)||text(ack).slice(0,1500)!==importNotice){
          stop('PARTIAL');
        }
        return false;
      }
      if(direct&&select('[role=dialog],[role=alertdialog],dialog').length)stop('OVERWRITE');
      if(direct&&importReady())stop('SYNC_TARGET');
      if(importReady()) {
        if(!clickedAgain) {
          const pane=accountPane(),choices=all(newImport,pane);
          if(choices.length===1&&!choices[0].disabled&&text(pane).includes(job.character)){
            clickedAgain=true;tap(choices[0]);return false;
          }
        }
        return false;
      }
      if(!direct&&/导入成功|已成功导入|character imported|successfully imported|import complete/i.test(body))confirmed=true;
      level=getEditor();
      if(!level||level<job.minLevel||!find(share)||!find(head)|| (expectedLevel&&level<expectedLevel))return false;
      if(!direct&&(level!==before||oldTitle!==text(find(head))))confirmed=true;
      if(direct&&level>before)confirmed=true;
      if(!confirmed)return false;
      if(!finishedAt)finishedAt=Date.now();
      return Date.now()-finishedAt>1100;
    },20500,'NO_CONFIRMATION');
    guard();
    if(direct)syncButton(job);
    const values=stats();
    stage('exporting');
    const code=await exportCode(false,direct);
    if(direct&&intervened)stop('CHANGED');
    guard();emit({code,download:code===null,level,stats:values,partial,importNotice,listedLevel:expectedLevel});
  }
  port.onMessage.addListener(async job=>{
    if(initiated&&live&&job.verifiedBackup===true&&lastStage==='backup'){verifiedBackup=true;return}
    if(initiated || !live)return;initiated=true;
    addEventListener('pointerdown',onTouch,true);addEventListener('keydown',onTouch,true);
    try {await run(job)} catch(e) {
      if(!live)return;
      const error=/^[A-Z_]{2,30}$/.test(e.message)?e.message:'LAYOUT';
      let info={}; if(!['AUTH','LOGIN'].includes(error)){try{info=detail(job.character)}catch{}}
      emit({error,at:lastStage,info});
    }
  });
})();
