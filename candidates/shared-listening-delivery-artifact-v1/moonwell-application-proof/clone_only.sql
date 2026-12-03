-- TEST ONLY: verify already-released passwordless callback runtime; no DDL or DML.
BEGIN TRANSACTION READ ONLY;
SELECT 1;
ROLLBACK;
