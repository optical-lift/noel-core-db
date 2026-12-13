#!/usr/bin/env python3
import tempfile
import unittest
from pathlib import Path
from importlib.machinery import SourceFileLoader

sanitize_module=SourceFileLoader("atlas_schema_sanitize",str(Path(__file__).with_name("atlas-fictional-schema-sanitize.py"))).load_module()

class SchemaSanitizeTests(unittest.TestCase):
    def test_balanced_restore_trigger_statements_are_removed(self):
        with tempfile.TemporaryDirectory() as d:
            src=Path(d)/"source.sql"; out=Path(d)/"sanitized.sql"
            src.write_text("CREATE TABLE a(id int);\nALTER TABLE public.a DISABLE TRIGGER ALL;\nINSERT INTO a VALUES(1);\nALTER TABLE public.a ENABLE TRIGGER ALL;\n")
            self.assertEqual(sanitize_module.sanitize(src,out),(1,1))
            self.assertEqual(out.read_text(),"CREATE TABLE a(id int);\nINSERT INTO a VALUES(1);\n")
    def test_unbalanced_restore_trigger_statements_fail_closed(self):
        with tempfile.TemporaryDirectory() as d:
            src=Path(d)/"source.sql"; out=Path(d)/"sanitized.sql"
            src.write_text("ALTER TABLE public.a DISABLE TRIGGER ALL;\n")
            with self.assertRaisesRegex(ValueError,"unbalanced"):
                sanitize_module.sanitize(src,out)
            self.assertFalse(out.exists())

if __name__=="__main__": unittest.main()
