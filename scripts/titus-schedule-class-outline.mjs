// Deterministic checks for the cumulative Course outline returned by Unit creation.
import assert from "node:assert/strict";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

export function selectNewlyCreatedClass({outline, previousUnitIds, requestedTitle}) {
  assert(Array.isArray(outline?.units), "Course create response must include its cumulative units outline");
  const units = outline.units;
  const ids = units.map(item => item?.unitId);
  assert(ids.every(id => typeof id === "string" && UUID.test(id)), "every outlined Class must have a valid Unit ID");
  assert.equal(new Set(ids).size, ids.length, "cumulative Course outline contains duplicate Unit IDs");
  const prior = previousUnitIds instanceof Set ? previousUnitIds : new Set(previousUnitIds);
  assert([...prior].every(id => ids.includes(id)), "cumulative Course outline dropped a previously created Class");
  const created = units.filter(item => !prior.has(item.unitId));
  assert.equal(created.length, 1, "exactly one newly created Class must appear in the cumulative outline");
  assert.equal(created[0].title, requestedTitle, "new Class title must match the requested title");
  return created[0];
}

export function assertPreparedClassSet(classes, expectedCount) {
  assert.equal(classes.length, expectedCount, "all expected Classes must be prepared before sealing");
  assert(classes.every(item => UUID.test(item.unitId)), "prepared Class Unit IDs must be valid UUIDs");
  assert(classes.every(item => UUID.test(item.activityId)), "activity markers must be valid UUIDs");
  assert(classes.every(item => UUID.test(item.revisionId)), "each Class must retain its exact saved revision ID");
  assert(classes.every(item => item.basedOnRevision === 0), "each saved Class must begin at revision zero");
  assert.equal(new Set(classes.map(item => item.unitId)).size, expectedCount, "prepared Class IDs must be distinct");
  assert.equal(new Set(classes.map(item => item.activityId)).size, expectedCount, "activity markers must be distinct");
  assert.equal(new Set(classes.map(item => item.revisionId)).size, expectedCount, "initial revision IDs must be distinct");
  for (const item of classes) {
    const expected = `## Question {#titus-activity:${item.activityId}}\n\nWhat did you observe?`;
    assert.equal(item.body, expected, "Class source must contain a valid activity heading and question on separate lines");
  }
}

export function assertSealedClassSet({sealed, snapshot, classes, expectedCount}) {
  assert(sealed?.courseVersionId && sealed?.snapshotId, "one immutable sealed edition and snapshot are required");
  const units = snapshot?.curriculum?.units;
  assert(Array.isArray(units), "sealed edition must expose its captured Class revisions to the author");
  assert.equal(units.length, expectedCount, "sealed edition must contain every prepared Class exactly once");
  assert.equal(classes.length, expectedCount);
  const byId = new Map(units.map(item => [item.unitId, item]));
  assert.equal(byId.size, expectedCount, "sealed edition must not contain duplicate Class IDs");
  for (const item of classes) {
    const sealedUnit = byId.get(item.unitId);
    assert(sealedUnit, "sealed edition must contain each prepared Class");
    assert.equal(sealedUnit.title, item.title);
    assert.equal(sealedUnit.revisionId, item.revisionId, "sealed edition must capture the exact saved initial revision");
    assert.equal(sealedUnit.revisionNumber, 1, "sealed edition must capture each Class's initial revision");
    assert.equal(sealedUnit.text, item.body, "sealed edition must preserve exact source text");
  }
}
