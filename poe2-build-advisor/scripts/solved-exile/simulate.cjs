'use strict';
const { deflateSync } = require('node:zlib');
const origin = 'https://app.solvedexile.com';
// Only this fictional build is imported online.
const demo = '<PathOfBuilding2><Build className="Duelist" ascendClassName="Master at Arms" level="65" mainSocketGroup="1" characterLevelAutoMode="false" targetVersion="0_1"/><Tree activeSpec="1"><Spec treeVersion="1_0" classId="3" classInternalId="3" ascendClassId="1" ascendancyInternalId="Duelist1" nodes="50986,62386"/></Tree><Skills activeSkillSet="1"><SkillSet id="1"><Skill mainActiveSkill="1" enabled="true" set1="true"><Gem nameSpec="Eviscerate" level="14" quality="0" enabled="true" gemId="Metadata/Items/Gems/SkillGemEviscerate" skillId="EvisceratePlayer" variantId="Eviscerate"/></Skill></SkillSet></Skills><Items activeItemSet="1"><Item id="1">Rarity: NORMAL\nMontante\nItem Level: 60\nImplicits: 0</Item><ItemSet id="1" weaponSet="1"><Slot name="Weapon 1" itemId="1"/></ItemSet></Items></PathOfBuilding2>';

function extract(text, side) {
  const rows = text.split(/\r?\n/).map(s => s.trim()).filter(s => s && !/^[▲▼]|^\([+−-].*%\)$/.test(s));
  const info = side.split(/\r?\n/).map(s => s.trim());
  const get = (lines, name) => {
    const i = lines.indexOf(name);
    return i < 0 ? null : lines[i + 1] || null;
  };
  const average = get(rows, 'Average Damage') || get(rows, 'Skill Average Hit') || get(info,'Average damage');
  const dps = get(rows, 'Skill DPS') || get(info,'Skill DPS');
  if (!average || !/^[\d,.]+[kKmM]?$/.test(average)) throw Error('missing damage');
  const stats = {};
  for (const k of ['Life','Mana','Spirit','Mana cost','Life cost','Hit chance','Armour','Evasion rating','Mana regen','Effective HP'])
    stats[k] = get(info, k);
  return { average, dps, hit: get(rows,'MH Hit Damage'),  stats,
    warnings: rows.slice(1, Math.max(1,rows.indexOf('Sections'))).join(' ').slice(0,300) };
}

async function run(inputs) {
  const { chromium } = require('playwright-core');
  const browser = await chromium.launch({channel:'chrome',headless:true});
  let step = 'start';
  try {
    const results = [];
    // Separate contexts prevent cached results or unsaved changes crossing between builds.
    for (const input of inputs) {
      const ctx = await browser.newContext({locale:'en-US',serviceWorkers:'block',viewport:{width:1600,height:950}});
      await ctx.routeWebSocket('**/*', ws => ws.close());
      const page = await ctx.newPage();
      page.setDefaultTimeout(50000);
      const role = (name, type='button') => page.getByRole(type,{name,exact:true}).first();
      const box = page.getByRole('textbox',{name:'PoB import code'});
      const panel = role('Calcs','tabpanel');
      const side = role('Build statistics','complementary');
      async function submit(xml, skill, level, asc, weaponSet) {
        step+=' / fill'; await box.fill(deflateSync(xml).toString('base64url'));
        step+=' / submit'; await role('Import as new build').click();
        // The sole prior build in this fresh context is our own synthetic fixture.
        if (weaponSet) {
          const discard = role('Discard');
          await box.waitFor({state:'hidden',timeout:2000}).catch(()=>{});
          if (await discard.isVisible() && await page.getByRole('button',{name:'Builds: Eviscerate Master at Arms',exact:true,includeHidden:true}).count() === 1)
            await discard.click();
        }
        await box.waitFor({state:'hidden'});
        step+=' / level'; await page.getByText(new RegExp('Lv\\s*'+level+'\\b')).first().waitFor();
        step+=' / calcs'; await role('Calcs','tab').click();
        const selector = panel.getByRole('combobox',{name:'Skill',exact:true});
        await selector.waitFor();
        await page.waitForFunction(()=>/MH Average Hit|Average Damage|Skill Average Hit/.test(document.body.innerText));
        await page.waitForTimeout(1100);
        step+=' / stable'; await role('Recalculating build','status').waitFor({state:'hidden'});
        const chosen=(await selector.innerText()).trim();
        const [active, set] = chosen.split('\n');
        if (active !== skill) throw Error('skill');
        if (weaponSet && set && set !== ['','I','II','III'][weaponSet]) throw Error('weapon set');
        if (!(await page.locator('body').innerText()).includes('Lv '+level+' '+asc)) throw Error('class');
        const selected=await panel.getByRole('radio',{checked:true}).allInnerTexts();
        const stats = extract(await panel.innerText(),await side.innerText());
        return {...stats, selected, displayedSet:set || null};
      }
      // Retry a stalled public landing page once, before any build is imported.
      for (let attempt = 0; attempt < 2; attempt++) {
        try {
          step = 'loading public app';
          await page.goto(origin+'/',{waitUntil:'domcontentloaded'});
          step = 'opening synthetic import';
          await role('Path of Exile 2','radio').click();
          await role('Paste a build code').click();
          await box.waitFor();
          break;
        } catch (e) {
          if (attempt || e.name !== 'TimeoutError') throw e;
        }
      }
      step = 'synthetic warmup';
      await submit(demo,'Eviscerate',65,'Master at Arms');
      step = 'isolation';
      // No online fallback after this point.
      await ctx.setOffline(true);
      await ctx.route('**/*',r=>r.abort());
      page.setDefaultTimeout(20000);
      await role('Builds: Eviscerate Master at Arms').click();
      await role('Import').click();
      if (!await box.isVisible()) await role('Paste a build').click();
      await box.waitFor();
      const {xml,...meta} = input;
      const url = new URL(page.url());
      if (url.origin !== origin || !url.pathname.startsWith('/poe2') || await page.evaluate(()=>navigator.onLine))
        throw Error('offline check');
      step = 'offline calculation '+(results.length+1);
      const result = await submit(xml,meta.skill,meta.level,meta.ascendancy,meta.weaponSet);
      results.push({...meta,...result});
      await ctx.close();
    }
    return results;
  } catch(e) {
    throw Error('Stopped at '+step+' ('+e.name+').');
  } finally { await browser.close(); }
}

module.exports = {extract};
if (require.main === module) {
  let inputs;
  try {
    const raw = require('node:fs').readFileSync(0,'ascii').trim();
    inputs = JSON.parse(Buffer.from(raw,'base64').toString('utf8'));
  } catch {
    console.error('Expected simulate.ps1 input.');
    process.exit(1);
  }
  run(inputs).then(r=>console.log(JSON.stringify(r))).catch(e=>{
    console.error(e.message.startsWith('Stopped at') ? e.message : 'Cannot start isolated simulator.');
    process.exitCode=1;
  });
}
