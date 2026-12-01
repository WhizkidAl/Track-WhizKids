/* New checkpoint prompts. Labelled answers use support_note so they travel with
   existing daily views, coordinator reports and CSV exports. No backfill. */
'use strict';
window.trackerSupportObservations={
 groups:[
  ['signs','What did you notice?',['Change in movement / activity','Change in voice / communication','Withdrawing / stopping','Physical signs of distress','No difficulty noticed','Other / unsure']],
  ['request','Did they ask for a break or help?',['Used words','Used a card / gesture','An adult prompted the request','No request noticed','Not sure']],
  ['offered','Was support offered?',['Yes','No','Not sure']],
  ['timing','When was support offered?',['Before difficulty','At the first signs','After difficulty increased','Not sure / not applicable']]
 ],
 html(key){
  const e=v=>String(v).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  return '<div id="'+key+'_observation" class="new-support-observation"><p><strong>Quick support snapshot</strong> · Tick what you know. Everything here is optional; an unticked box does not mean “no”.</p>'+this.groups.map(([id,title,options])=>'<fieldset class="support-group" style="border:0;padding:0"><legend class="section-label">'+title+(id==='signs'||id==='request'?' <small>(choose any)</small>':' <small>(choose one)</small>')+'</legend><div class="chip-grid">'+options.map(label=>'<label class="check-chip"><input type="'+(id==='signs'||id==='request'?'checkbox':'radio')+'" name="'+key+'_observation_'+id+'" value="'+e(label)+'"><span>'+e(label)+'</span></label>').join('')+'</div></fieldset>').join('')+'<label class="field"><span>About when did you first notice difficulty? <em>optional</em></span><input type="text" maxlength="60" id="'+key+'_noticed" placeholder="e.g. 10:15, after recess, or not sure"></label></div>';
 },
 existing(key){return !!records.find(r=>r.date===document.getElementById('date').value)?.checkpoints?.[key]?.saved;},
 refresh(){for(const cp of checkpoints){const el=document.getElementById(cp.key+'_observation');if(el)el.hidden=this.existing(cp.key);}},
 clear(){document.querySelectorAll('.new-support-observation input').forEach(x=>{if(x.type==='text')x.value='';else x.checked=false;});this.refresh();},
 note(key,note){
  if(this.existing(key))return note||null;
  const lines=this.groups.map(([id,title])=>{const values=[...document.querySelectorAll('[name="'+key+'_observation_'+id+'"]:checked')].map(x=>x.value);return values.length?title+' '+values.join('; '):'';}).filter(Boolean);
  const time=document.getElementById(key+'_noticed')?.value.trim();
  if(time)lines.push('First noticed: '+time);
  const snapshot=lines.length?'Support snapshot:\n'+lines.join('\n'):'';
  if(snapshot&&note.endsWith(snapshot))return note;
  return [note,snapshot].filter(Boolean).join('\n\n')||null;
 }
};
document.addEventListener('change',event=>{
 const field=event.target;
 if(field.type==='checkbox'&&field.name?.includes('_observation_')&&field.checked){
  const exclusive=['No difficulty noticed','No request noticed','Not sure'];
  document.querySelectorAll('[name="'+field.name+'"]').forEach(x=>{if(x!==field&&(exclusive.includes(field.value)||exclusive.includes(x.value)))x.checked=false;});
 }
 if(typeof checkpoints==='undefined')return; // Setup preview has no tracker state or saves.
 const key=event.target.name?.replace(/_regulation$/,'');
 if(event.target.name?.endsWith('_regulation')&&!trackerSupportObservations.existing(key)&&event.target.value!=='Settled')toggleCheckpointDetails(key,true);
 if(event.target.id==='date'||event.target.id==='participant'){
  const date=document.getElementById('date').value;
  if(event.target.id==='date'&&records.some(r=>r.date===date))editRecord(date);
  else {resetForm();document.getElementById('date').value=date;trackerSupportObservations.refresh();renderTrackerAccess();}
 }
});
