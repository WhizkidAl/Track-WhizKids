'use strict';
// A coordinator's report contribution activates the review stage for this consultation.
const originalRenderContributions = renderContributions;
const originalSaveEntry = saveEntry;
const reviewHomes = new Map();
const reviewLabels = new Map();
function moveForReview(id, destination, before = null) {
 const node = el(id);
 if (!reviewHomes.has(id)) { const marker = document.createComment(id); node.before(marker); reviewHomes.set(id, marker); }
 destination.insertBefore(node, before);
}
function restoreReviewLayout() {
 for (const [id, marker] of reviewHomes) marker.after(el(id));
 el('reviewIntro')?.remove();
 el('reviewResponseStart')?.remove();
 for (const [node,text] of reviewLabels) node.textContent=text;
 document.querySelectorAll('.review-reading,.review-writing').forEach(node=>node.classList.remove('review-reading','review-writing'));
}
renderContributions = function () {
 const fingerprintBefore = lastFingerprint;
 originalRenderContributions();
 if (fingerprintBefore === lastFingerprint) return;
 const review = contributions.some(c => c.author_id === current?.coordinator_user_id && c.payload.discussion_stage === 'tracker_review');
 restoreReviewLayout();
 if (!review) return;
 const intro = document.createElement('section'); intro.id = 'reviewIntro'; intro.className = 'card';
 intro.innerHTML = '<h2>Discuss the report and next steps</h2><p>Read the report already circulated and the findings below. Use <strong>Reply / ask a question</strong> on the report or any suggestion. You can agree, suggest a change, add missing context or ask a question. You do not need to complete every section.</p><p><a href="#contributions">Read findings and current suggestions</a> · <a href="#commentForm">Add a general comment</a> · <a href="#proposalsSection">Suggest another next step</a></p>';
 el('purposeSection').after(intro);
 moveForReview('commentForm', intro);
 moveForReview('contributions', el('consultation'), el('incidentSection'));
 el('contributions').classList.add('review-reading');
 const boundary=document.createElement('section');boundary.id='reviewResponseStart';boundary.className='card notice review-writing';
 boundary.innerHTML='<p class="eyebrow">YOUR TURN · OPTIONAL RESPONSE FORMS</p><h2>You have finished reading the team contributions</h2><p><strong>The sections below are places for you to add information.</strong> They are not more of Alex’s suggestions. Choose only the section you need; you do not need to answer every question.</p><div class="actions"><a href="#commentForm">Comment on the report or ask a question</a><a href="#incidentSection">Add incident details</a><a href="#supportsSection">Describe an existing support</a><a href="#proposalsSection">Suggest a next step</a><a href="#contributions">Back to team contributions</a></div>';
 el('contributions').after(boundary);
 for(const [id,label] of [['incidentSection','YOUR RESPONSE · INCIDENT DETAILS (OPTIONAL)'],['supportsSection','YOUR RESPONSE · EXISTING SUPPORTS (OPTIONAL)'],['proposalsSection','YOUR RESPONSE · SUGGEST A NEXT STEP (OPTIONAL)']]) {
  const section=el(id),eyebrow=section.querySelector('.eyebrow');if(!reviewLabels.has(eyebrow))reviewLabels.set(eyebrow,eyebrow.textContent);eyebrow.textContent=label;section.classList.add('review-writing');
 }
 if(!el('reviewLayoutStyles')){const style=document.createElement('style');style.id='reviewLayoutStyles';style.textContent='.review-reading{border-top:5px solid #0f6fb8}.review-writing{border-top:5px solid #327657}.review-writing .eyebrow{color:#245e44}#reviewResponseStart{background:#edf8f1;padding:24px}#reviewResponseStart h2{font-size:24px}#reviewResponseStart a{display:inline-block;padding:8px 12px;border:1px solid #b0caba;border-radius:8px;background:white}';document.head.append(style);}
 const list = el('contributionList');
 const rows = [...list.querySelectorAll('article[data-entry]')];
 const record = row => contributions.find(c => c.id === row.dataset.entry);
 rows.sort((a,b) => (record(a).payload.review_order ?? 100) - (record(b).payload.review_order ?? 100));
 const old = document.createElement('details'); old.innerHTML = '<summary>Earlier proposals — superseded or consolidated (history retained)</summary>';
 for (const row of rows) {
  const c = record(row);
  if (c.payload.title) row.querySelector('h3').textContent = c.payload.title;
  if (c.payload.status === 'superseded') { row.querySelector('h3').textContent = 'Superseded / consolidated — '+(c.payload.title || kindLabels[c.kind]); old.append(row); }
  else list.append(row);
 }
 if (old.querySelector('article')) list.append(old);
};
// Preserve review titles/status when the author edits the ordinary answer fields.
saveEntry = function(kind, payload, form) {
 const saved = contributions.find(c => c.id === form?.dataset.editId);
 return originalSaveEntry(kind, saved ? {...saved.payload, ...payload} : payload, form);
};

