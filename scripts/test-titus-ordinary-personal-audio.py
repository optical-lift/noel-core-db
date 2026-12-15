import pathlib
import subprocess
import os
root=pathlib.Path(__file__).resolve().parents[1]
candidate=(root/"candidates/titus_radio_ordinary_personal_audio_v1/candidate.sql").read_text()
legacy=(root/"candidates/radio_completed_intake_v1/candidate.sql").read_text()
start=legacy.index("CREATE FUNCTION titus.validate_radio_completed_intake_manifest_v1(")
end=legacy.index("END $manifest$;",start)+len("END $manifest$;")
helper=candidate[candidate.index("CREATE FUNCTION titus.validate_radio_ordinary_personal_manifest_v1("):candidate.index("CREATE OR REPLACE FUNCTION public.titus_radio_prepare_completed_intake_self_api_v1(")]
# Real PostgreSQL descriptor tests only; the full signed lifecycle needs the installed schema clone.
post=(root/"candidates/titus_radio_ordinary_personal_audio_v1/postconditions.sql").read_text().split(" IF has_function_privilege('anon'",1)[0]+"END $check$;\n"
sql="CREATE SCHEMA titus; CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role;\n"+legacy[start:end]+"\n"+helper+"\n"+post
subprocess.run(["psql",os.environ["TEST_DATABASE_URL"],"-X","-v","ON_ERROR_STOP=1"],input=sql,text=True,check=True)

# Run the exact old and corrected catalog functions on the same isolated
# query fixture. Existing authority results are simulated, never signed.
integrated=(root/"candidates/titus_person_first_integrated_v1/candidate.sql").read_text()
def catalog_function(source):
    start=source.index("CREATE OR REPLACE FUNCTION public.titus_radio_catalog_self_api_v1(")
    end=source.index("END $catalog$;",start)+len("END $catalog$;")
    return source[start:end]
fixture=(root/"candidates/titus_radio_ordinary_personal_audio_v1/catalog_query_fixture.sql").read_text()
checks=(root/"candidates/titus_radio_ordinary_personal_audio_v1/catalog_query_checks.sql").read_text()
reproduce="DO $$ BEGIN IF jsonb_array_length(public.titus_radio_catalog_self_api_v1(NULL)->'publications')<>0 THEN RAISE EXCEPTION 'original catalog defect not reproduced'; END IF; END $$;"
subprocess.run(["psql",os.environ["TEST_DATABASE_URL"],"-X","-v","ON_ERROR_STOP=1"],
    input=fixture+"\n"+catalog_function(integrated)+"\n"+reproduce+"\n"+catalog_function(candidate)+"\n"+checks,
    text=True,check=True)
