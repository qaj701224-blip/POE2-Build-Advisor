'use strict';
// Only user-supplied Solved Exile links. No persistent account, credentials or direct game API.
const fs = require('node:fs/promises');
const path = require('node:path');
const {inflateSync} = require('node:zlib');
const origin = 'https://app.solvedexile.com';
const maxBytes = 16 * 1024 * 1024;
function checkXml(raw) {
  if (raw.length > maxBytes) throw Error('导出文件过大');
  const text = raw.toString('utf8');
  if (/<!DOCTYPE/i.test(text) || !/^\s*(?:<\?xml[^?]*\?>\s*)?<PathOfBuilding2>/.test(text) || !/<\/PathOfBuilding2>\s*$/.test(text)) {
    throw Error('需要完整的 PoE2 XML');
  }
  return raw;
}
async function fromLink(src, demo) {
  const url = new URL(src);
  if (url.origin !== origin || url.username || url.password || (!demo && (url.pathname === '/' || /^\/poe[12]\/?$/.test(url.pathname)) && !url.hash && !url.search) || /login|oauth|callback|authorize|access_token|refresh_token/i.test(src)) {
    throw Error('只接受 Solved Exile 的公开 BD 链接，不能输入授权地址或首页。');
  }
  const {chromium} = require('playwright-core');
  const browser = await chromium.launch({channel:'chrome',chromiumSandbox:true,headless:true});
  try {
    const page = await browser.newPage({locale:'en-US',viewport:{width:1580,height:950},acceptDownloads:true});
    page.setDefaultTimeout(15000);
    await page.route('**/*',route=>{
      const req=route.request();
      if (req.isNavigationRequest() && new URL(req.url()).origin !== origin) return route.abort();
      return route.continue();
    });
    const response=await page.goto(url.href,{waitUntil:'domcontentloaded',timeout:30000});
    if (!response?.ok()) throw Error('公开链接无法访问');
    const button = name => page.getByRole('button',{name,exact:true}).first();
    await page.getByText(/^(Share|Welcome to Solved Exile|Open in editor)$/).first().waitFor({state:'visible'});
    await page.waitForTimeout(1200);
    if (await page.getByText('Welcome to Solved Exile',{exact:true}).isVisible()) await button('Close').click();
    if (await button('Open in editor').isVisible()) await button('Open in editor').click();
    if (!demo) {
      await page.getByRole('button').filter({hasText:/Lv\s+([2-9]|[1-9][0-9]|100)\s+/}).first().waitFor();
    }
    await button('Share build').click();
    await button('More export options').click();
    const [dl] = await Promise.all([page.waitForEvent('download'),button('Download .xml').click()]);
    if (!/\.xml$/i.test(dl.suggestedFilename())) throw Error('文件名非 XML');
    const fp = await dl.path();
    if ((await fs.stat(fp)).size > maxBytes) throw Error('文件超限');
    const raw = checkXml(await fs.readFile(fp));
    if (!demo && (!/<Slot\b[^>]*\bitemId="[1-9]/.test(raw.toString()) || !/<Gem\b/.test(raw.toString()))) throw Error('未读取到已装备物品与技能');
    return raw;
  } finally { await browser.close(); }
}
async function main() {
  const [src,out] = process.argv.slice(2);
  if (!src || !out || path.extname(out).toLowerCase() !== '.xml') throw Error('参数：公开链接或本地代码文本文件、新 XML 路径');
  let raw;
  if (src==='--demo' || /^https:\/\//.test(src)) raw=await fromLink(src==='--demo'?origin+'/poe2':src,src==='--demo');
  else {
    if ((await fs.stat(src)).size>maxBytes) throw Error('输入过大');
    const code=(await fs.readFile(src,'utf8')).trim();
    if(!/^[a-zA-Z0-9+/_-]+=*$/.test(code)) throw Error('请使用 Copy build code 的文本');
    raw=checkXml(inflateSync(Buffer.from(code,'base64url'),{maxOutputLength:maxBytes}));
  }
  await fs.writeFile(out,raw,{flag:'wx'});
  console.log('XML 已另存，请用 char-report.ps1 -XmlOnly -Build 核对职业、等级与装备。', path.resolve(out));
}
main().catch(e=>{ console.error('导出未完成。',e.name==='TimeoutError'?'页面状态无法确认，请直接下载 XML。':String(e.message).split('\n')[0].replace(/https?:\/\/\S+/g,'[网址]'));process.exitCode=1; });
