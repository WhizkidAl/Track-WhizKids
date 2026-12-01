'use strict';
// A coordinator's report contribution activates the review stage for this consultation.
const originalRenderContributions = renderContributions;
const originalSaveEntry = saveEntry;
const reviewHomes = new Map();
function moveForReview(id, destination, before = null) {
 const node = el(id);
 if (!reviewHomes.has(id)) { const marker = document.createComment(id); node.before(marker); reviewHomes.set(id, marker); }
 destination.insertBefore(node, before);
}
function restoreReviewLayout() {
 for (const [id, marker] of reviewHomes) marker.after(el(id));
 el('reviewIntro')?.remove();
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

