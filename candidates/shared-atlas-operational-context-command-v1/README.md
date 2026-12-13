# Shared Atlas operational context command v1

This candidate combines the exact accepted operational-connection anchor source from candidate #3450 with one additive registry row for the fixed `operational.context.discover` personal read command. The original source body is preserved byte-for-byte except for the appended command registration before its transaction commit. The original successful signed clone #48213510986 and numbered rehearsal #48231033940 remain historical evidence for the unchanged anchor source. This combined candidate still requires its own governed generation and current-schema disposable-clone validation because the registry row changes the exact package.

The command is a read of only the current signed anchor's principal and carrier IDs. Its registry row creates no authorization, grant, credential, broad access, or Ledger/Course scope. Credential activation remains a separate owner-held step. Existing SK101 behavior and credentials are independent.

No live database mutation or release is part of this candidate.
