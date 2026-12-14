"""Exact source recovery plus actual synthetic codec/structure proof. No DB or network."""
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest
from pglast import ast, parse_sql

ROOT=Path(__file__).resolve().parents[1]
DIR=ROOT/"candidates/radio_completed_intake_v1"
sys.path.insert(0,str(ROOT))
from host.moonwell.completed_media_verifier import inspect_audio,compare_timeline
from host.moonwell.completed_original_verifier import _origin,SessionUnavailable

PINS={
 "radio_completed_production_intake_candidate.sql":"bb4e085a2d08f3c501f0aeb7c6e5379ff58d1cd2",
 "radio_completed_production_custody_candidate.sql":"588a3e60a5fe5ac6d4afc89b21ee6ea9d4d10ee6",
 "radio_completed_production_binding_candidate.sql":"f18471dd6ab8709995da7c094645bffacc874200",
 "radio_completed_media_verification_candidate.sql":"972435ca503de3b273161defe337bee54a1ca01d",
}
HOST_PINS={
 "completed_original_verifier.py":"4a865c191367f910ca93a37c8996a00742849a70",
 "completed_media_verifier.py":"686df45cb1b975314e0daacc0de6abaff9883095",
 "session_store.py":"4611afb9f0084473de984b699fb717c790a22dc7",
}
def blob(raw):
    return hashlib.sha1(b"blob "+str(len(raw)).encode()+b"\0"+raw).hexdigest()

def make_media(directory):
    directory=Path(directory)
    chapter={"ordinal":1,"title":"Fictional section","startMs":0,"endMs":4000}
    meta=directory/"chapters.ffmeta"
    meta.write_text(";FFMETADATA1\n[CHAPTER]\nTIMEBASE=1/1000\nSTART=0\nEND=4000\ntitle=Fictional section\n")
    continuous=directory/"continuous.m4b"
    track=directory/"class-01.mp3"
    def ffmpeg(args):
        subprocess.run(["ffmpeg","-nostdin","-v","error","-y",*args],check=True,capture_output=True,timeout=60)
    ffmpeg(["-f","lavfi","-i","sine=frequency=440:sample_rate=44100",
            "-f","ffmetadata","-i",str(meta),"-map","0:a","-map_metadata","1","-map_chapters","1",
            "-t","4","-c:a","aac","-b:a","96k","-f","mp4",str(continuous)])
    ffmpeg(["-i",str(continuous),"-map","0:a","-c:a","libmp3lame","-b:a","128k",str(track)])
    meta.unlink()
    metadata={"title":"Fictional Radio audio-first","durationSeconds":4,"continuousAudio":continuous.name,
              "chapters":[chapter],"classes":[{"ordinal":1,"title":"Fictional class","file":track.name,"startMs":0,"endMs":4000}]}
    (directory/"publication-metadata.json").write_text(json.dumps(metadata))
    (directory/"release-verification.json").write_text(json.dumps({"fictional":True,"publicationApproved":False}))
    def descriptor(path,role,mime):
        data=path.read_bytes()
        return {"role":role,"ordinal":1,"name":path.name,"mimeType":mime,"byteSize":len(data),"sha256":hashlib.sha256(data).hexdigest()}
    manifest=[descriptor(continuous,"continuous_audio","audio/mp4"),descriptor(track,"class_audio","audio/mpeg"),
              descriptor(directory/"publication-metadata.json","publication_metadata","application/json"),
              descriptor(directory/"release-verification.json","release_receipt","application/json")]
    return metadata,manifest

class CompletedIntakeSource(unittest.TestCase):
    def test_exact_components_transaction_and_host_pins(self):
        sql=(DIR/"candidate.sql").read_bytes()
        self.assertTrue(sql.startswith(b"BEGIN;\n"))
        self.assertTrue(sql.endswith(b"COMMIT;\n"))
        expected=b"BEGIN;\n"
        for index,(name,pin) in enumerate(PINS.items()):
            start=f"-- BEGIN EXACT HELD COMPONENT {name} {pin}\n".encode()
            end=f"-- END EXACT HELD COMPONENT {name}\n".encode()
            self.assertEqual(sql.count(start),1)
            self.assertEqual(sql.count(end),1)
            part=sql.split(start,1)[1].split(end,1)[0]
            self.assertEqual(blob(part),pin)
            expected+=start+part+end+(b"\n" if index<len(PINS)-1 else b"")
        self.assertEqual(sql,expected+b"\nCOMMIT;\n")
        parsed=parse_sql(sql.decode())
        self.assertEqual([i for i,x in enumerate(parsed) if isinstance(x.stmt,ast.TransactionStmt)],[0,len(parsed)-1])
        self.assertGreater(len(parse_sql((DIR/"postconditions.sql").read_text())),0)
        for name,pin in HOST_PINS.items():
            self.assertEqual(blob((ROOT/"host/moonwell"/name).read_bytes()),pin)
    def test_no_unreviewed_publication_or_rights_writer(self):
        sql=(DIR/"candidate.sql").read_text()
        self.assertNotRegex(sql,r"(?i)INSERT\s+INTO\s+titus\.radio_(?:publication_receipts|publication_staging|distribution_rights|verified_artifact_admissions)_v1")
        self.assertNotRegex(sql,r"(?i)CREATE\s+(?:OR REPLACE\s+)?FUNCTION\s+public\.titus_radio_(?:publish_edition|stage_edition|authorize_playback)_self_api_v1")
        self.assertIn("classContentEquivalenceVerified',false",sql)
        self.assertIn("publicationApproved',false",sql)
        self.assertIn("successor.supersedes_relationship_id=em.id",sql)
        self.assertEqual(len(re.findall(r"CREATE FUNCTION public\.titus_radio_",sql)),8)
        self.assertEqual(len(re.findall(r"CREATE FUNCTION transcript_core_callback_v1\.private_verify_completed_",sql)),2)
        self.assertEqual(len(re.findall(r"CREATE POLICY radio_completed_intake_",sql)),7)
    def test_host_origin_rejects_other_targets(self):
        for origin in ("http://localhost:55321","http://127.0.0.1:54321","https://example.invalid","http://127.0.0.1:55321/path"):
            with self.assertRaises(SessionUnavailable):
                _origin(origin)
        self.assertEqual(_origin("http://127.0.0.1:55321"),"http://127.0.0.1:55321")
    def test_actual_codec_and_host_structural_verifier(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory=Path(tmp)
            metadata,manifest=make_media(directory)
            continuous=inspect_audio(directory,manifest[0])
            classes={manifest[1]["name"]:inspect_audio(directory,manifest[1])}
            self.assertEqual(compare_timeline(metadata,continuous,classes),(1,1,4000))
            wrong=json.loads(json.dumps(metadata))
            wrong["chapters"][0]["title"]="wrong fictional title"
            with self.assertRaises(RuntimeError):
                compare_timeline(wrong,continuous,classes)
            wrong=json.loads(json.dumps(metadata))
            wrong["classes"][0]["endMs"]=2000
            with self.assertRaises(RuntimeError):
                compare_timeline(wrong,continuous,classes)
            with self.assertRaises(RuntimeError):
                inspect_audio(directory,{**manifest[0],"sha256":"0"*64})
    def test_gateway_timeout_recovery_fails_closed(self):
        import importlib.util
        spec=importlib.util.spec_from_file_location("signed_completed_recovery",ROOT/"scripts/verify-radio-completed-intake-signed.py")
        witness=importlib.util.module_from_spec(spec)
        spec.loader.exec_module(witness)
        def scenario(statuses,stored,expect=None,readback_error=False):
            events=[]
            responses=iter(statuses)
            slots=iter(stored)
            def send():
                events.append("send")
                return next(responses),b""
            def slot():
                events.append("slot")
                return {"stored":next(slots)}
            def verify():
                events.append("verify")
                if readback_error:
                    raise AssertionError("byte mismatch")
            def pause(seconds):
                events.append(("pause",seconds))
            if expect:
                with self.assertRaisesRegex(AssertionError,expect):
                    witness.recover_signed_upload(send,slot,verify,pause)
            else:
                witness.recover_signed_upload(send,slot,verify,pause)
            return events
        self.assertEqual(scenario([201],[]),["send"])
        self.assertEqual(scenario([504,201],[False]),["send",("pause",1),"slot","send"])
        self.assertEqual(scenario([504],[True]),["send",("pause",1),"slot","verify"])
        self.assertEqual(scenario([504],[True],"byte mismatch",True),["send",("pause",1),"slot","verify"])
        self.assertEqual(scenario([403],[],"HTTP 403"),["send"])
        self.assertEqual(scenario([409],[],"HTTP 409"),["send"])
        self.assertEqual(scenario([504],[None],"explicit empty"),["send",("pause",1),"slot"])
        self.assertEqual(scenario([504,504,504],[False,False,False],"persisted"),
            ["send",("pause",1),"slot","send",("pause",2),"slot","send",("pause",4),"slot"])

    def test_listener_read_service_error_never_counts_as_denial(self):
        import importlib.util
        spec=importlib.util.spec_from_file_location("signed_completed_read",ROOT/"scripts/verify-radio-completed-intake-signed.py")
        witness=importlib.util.module_from_spec(spec)
        spec.loader.exec_module(witness)
        def exercise(statuses,expect=None):
            events=[]
            responses=iter(statuses)
            def send():
                events.append("read")
                return next(responses),b"fictional"
            def diagnostic(body):
                events.append("diagnostic")
                return "sanitized"
            def pause(seconds):
                events.append(("pause",seconds))
            if expect:
                with self.assertRaisesRegex(AssertionError,expect):
                    witness.require_signed_read_denial(send,diagnostic,pause)
            else:
                self.assertIn(witness.require_signed_read_denial(send,diagnostic,pause),(400,401,403,404))
            return events
        self.assertEqual(exercise([403]),["read"])
        self.assertEqual(exercise([500,404]),["read","diagnostic",("pause",1),"read"])
        self.assertEqual(exercise([504,503,500],"denial not established"),
            ["read","diagnostic",("pause",1),"read","diagnostic",("pause",2),"read","diagnostic"])
        self.assertEqual(exercise([200],"unexpected HTTP 200"),["read"])
        self.assertEqual(exercise([500,206],"unexpected HTTP 206"),["read","diagnostic",("pause",1),"read"])

    def test_signed_witness_real_fixture_shape(self):
        import importlib.util
        spec=importlib.util.spec_from_file_location("signed_completed",ROOT/"scripts/verify-radio-completed-intake-signed.py")
        witness=importlib.util.module_from_spec(spec)
        spec.loader.exec_module(witness)
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            title,manifest=witness.make_package(root)
            self.assertEqual(title,"Fictional Radio audio-first")
            self.assertEqual(len(manifest),13)
            meta=json.loads((root/"publication-metadata.json").read_text())
            continuous=next(s for s in manifest if s["role"]=="continuous_audio")
            classes=[s for s in manifest if s["role"]=="class_audio"]
            self.assertEqual(compare_timeline(meta,inspect_audio(root,continuous),
                {s["name"]:inspect_audio(root,s) for s in classes}),(43,6,24000))
            self.assertEqual(len({s["name"] for s in manifest}),13)
            self.assertEqual(witness.blob(DIR/"candidate.sql"),witness.CANDIDATE)

if __name__=="__main__":
    unittest.main()
