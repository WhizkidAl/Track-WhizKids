const fs=require('fs'),http=require('http'),path=require('path'),assert=require('node:assert/strict');
const {chromium}=require('playwright');const root=path.resolve(__dirname,'..');
function fixture(){
 window.saved=[];window.rows=[];window.days=[];
 const user={id:'writer',email:'writer@example.test'};
 window.supabase={createClient:()=>({auth:{getSession:async()=>({data:{session:{user}}}),onAuthStateChange:()=>{}},
 rpc:async n=>({data:n==='workspace_status'?{opened:true}:n==='tracker_assigned_clients'?[{id:'test',display_name:'Test participant'}]:[]}),
 from:table=>({select(){return this},eq(){return this},order(){return this},in(){return this},
 maybeSingle(){return Promise.resolve({data:table==='participant_access'?{can_write:true}:{id:'day'}})},
 upsert(row){window.saved.push(JSON.parse(JSON.stringify(row)));window.rows=[row];window.days=[{id:'day',tracking_date:document.getElementById('date').value}];return Promise.resolve({error:null});},
 then(resolve){resolve({data:table==='tracker_days'?window.days:table==='school_checkpoints'?window.rows:[]})}})})};
}
(async()=>{
 const server=http.createServer((req,res)=>{const f=path.join(root,new URL(req.url,'http://localhost').pathname);fs.readFile(f,(e,b)=>{res.writeHead(e?404:200,{'Content-Type':f.endsWith('.js')?'text/javascript':f.endsWith('.css')?'text/css':'text/html'});res.end(e?'':b);});});
 await new Promise(r=>server.listen(0,'127.0.0.1',r));
 const browser=await chromium.launch({executablePath:'C:/Program Files/Google/Chrome/Application/chrome.exe',headless:true});
 try{
  const p=await browser.newPage({viewport:{width:390,height:844}}),errors=[];p.on('pageerror',e=>errors.push(e.message));
  await p.addInitScript(fixture);await p.route('https://cdn.jsdelivr.net/**',r=>r.fulfill({body:''}));p.on('dialog',d=>d.accept());
  await p.goto(`http://127.0.0.1:${server.address().port}/index.html`);await p.waitForFunction(()=>typeof scheduleReady!=='undefined'&&scheduleReady);
  await p.locator('[name=midMorning_regulation]').nth(1).locator('..').click();
  assert.equal(await p.locator('#midMorning_observation').isVisible(),true);
  await p.locator('[name=midMorning_observation_request]').first().locator('..').click();
  await p.locator('[name=midMorning_observation_request]').nth(3).locator('..').click();
  assert.equal(await p.locator('[name=midMorning_observation_request]').first().isChecked(),false);
  await p.locator('[name=midMorning_observation_offered]').nth(1).locator('..').click();
  await p.locator('#midMorning_noticed').fill('After recess');await p.locator('#midMorning_supportNote').fill('Brief observation');
  await p.evaluate(()=>saveCheckpoint('midMorning'));
  const note=await p.evaluate(()=>window.saved[0].support_note);
  assert.match(note,/Was support offered\? No/);assert.match(note,/First noticed: After recess/);assert.match(note,/Brief observation/);
  assert.doesNotMatch(note,/When was support offered\?/); // Blank stays unknown, never inferred.
  assert.equal(await p.locator('#midMorning_observation').isVisible(),false);
  await p.evaluate(()=>saveCheckpoint('midMorning'));assert.equal(await p.evaluate(()=>window.saved[1].support_note),note);
  await p.evaluate(async()=>{window.rows[0].support_note='Original historical wording';await loadRecords();editRecord(document.getElementById('date').value);});
  assert.equal(await p.locator('#midMorning_observation').isVisible(),false);
  assert.equal(await p.locator('#midMorning_supportNote').inputValue(),'Original historical wording');
  await p.evaluate(()=>saveCheckpoint('midMorning'));assert.equal(await p.evaluate(()=>window.saved[2].support_note),'Original historical wording');
  await p.locator('#date').fill('2027-01-04');await p.locator('#date').dispatchEvent('change');
  assert.equal(await p.locator('[name=midMorning_observation_offered]:checked').count(),0);
  assert.equal(await p.locator('#midMorning_noticed').inputValue(),'');
  assert.equal(await p.locator('#midMorning_supportNote').inputValue(),'');
  assert.equal(await p.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth),true);
  assert.deepEqual(errors,[]);console.log('PASS: new snapshot saved and read back, blank preserved, old wording unchanged, no repeated snapshot, controls clear between dates, mobile width.');
 }finally{await browser.close();server.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
