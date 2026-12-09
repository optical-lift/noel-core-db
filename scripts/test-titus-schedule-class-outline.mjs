import assert from "node:assert/strict";
import {test} from "node:test";
import {selectNewlyCreatedClass,assertPreparedClassSet,assertSealedClassSet} from "./titus-schedule-class-outline.mjs";

const id=n=>"00000000-0000-4000-8000-"+String(n).padStart(12,"0");
test("selects the newly created Class from cumulative returned Course outlines",()=>{
 const first={units:[{unitId:id(1),title:"Observe a leaf 1"}]};
 const one=selectNewlyCreatedClass({outline:first,previousUnitIds:new Set(),requestedTitle:"Observe a leaf 1"});
 const prior=new Set([one.unitId]);
 const second={units:[{unitId:id(1),title:"Observe a leaf 1"},{unitId:id(2),title:"Observe a leaf 2"}]};
 assert.equal(selectNewlyCreatedClass({outline:second,previousUnitIds:prior,requestedTitle:"Observe a leaf 2"}).unitId,id(2));
 assert.throws(()=>selectNewlyCreatedClass({outline:{units:[{unitId:id(2),title:"Observe a leaf 2"}]},previousUnitIds:prior,requestedTitle:"Observe a leaf 2"}),/dropped a previously created Class/);
 assert.throws(()=>selectNewlyCreatedClass({outline:{units:[...second.units,{unitId:id(3),title:"wrong"}]},previousUnitIds:prior,requestedTitle:"Observe a leaf 2"}),/exactly one newly created Class/);
 assert.throws(()=>selectNewlyCreatedClass({outline:second,previousUnitIds:prior,requestedTitle:"wrong"}),/title must match/);
 assert.throws(()=>selectNewlyCreatedClass({outline:{units:[second.units[0],second.units[0]]},previousUnitIds:new Set(),requestedTitle:"Observe a leaf 1"}),/duplicate Unit IDs/);
});
test("validates unique markers, initial revisions, source text, and complete sealed snapshots",()=>{
 const classes=Array.from({length:12},(_,i)=>({
  unitId:id(i+1),activityId:id(i+101),revisionId:id(i+201),basedOnRevision:0,
  title:"Observe a leaf "+(i+1),
  body:"## Question {#titus-activity:"+id(i+101)+"}\n\nWhat did you observe?"
 }));
 assert.doesNotThrow(()=>assertPreparedClassSet(classes,12));
 const sealed={courseVersionId:id(301),snapshotId:id(302)};
 const snapshot={snapshotId:sealed.snapshotId,curriculum:{units:classes.map(x=>({
  unitId:x.unitId,title:x.title,revisionId:x.revisionId,revisionNumber:1,text:x.body
 }))}};
 assert.doesNotThrow(()=>assertSealedClassSet({sealed,snapshot,classes,expectedCount:12}));
 const missing={...snapshot,curriculum:{units:snapshot.curriculum.units.slice(1)}};
 assert.throws(()=>assertSealedClassSet({sealed,snapshot:missing,classes,expectedCount:12}),/every prepared Class/);
 const wrongRevision={...snapshot,curriculum:{units:snapshot.curriculum.units.map((x,i)=>i?x:{...x,revisionId:id(999)})}};
 assert.throws(()=>assertSealedClassSet({sealed,snapshot:wrongRevision,classes,expectedCount:12}),/exact saved initial revision/);
 const malformed=classes.map(x=>({...x})); malformed[0].body=malformed[0].body.replace("\n\n","\\n\\n");
 assert.throws(()=>assertPreparedClassSet(malformed,12),/separate lines/);
});
