import test from "node:test";
import assert from "node:assert/strict";
import { mailpitMessageHasRecipient, mailpitOtpFromMessage } from "./atlas-mailpit-otp.mjs";

const recipient = "fictional.home@example.invalid";

function assertExtracted(detail, expected) {
  const actual = mailpitOtpFromMessage(detail);
  if (actual !== expected) throw new Error("Mailpit OTP extraction did not match the synthetic fixture");
}

test("matches only an exact Mailpit To address", () => {
  const message = { To: [{ Name: "Fictional Person", Address: recipient }] };
  assert.equal(mailpitMessageHasRecipient(message, recipient.toUpperCase()), true);
  assert.equal(mailpitMessageHasRecipient(message, "other@example.invalid"), false);
  assert.equal(mailpitMessageHasRecipient({ To: [{ Address: "prefix-fictional.home@example.invalid" }] }, recipient), false);
});

test("extracts the fictional Supabase email verification token from Mailpit Text", () => {
  const detail = {
    Subject: "Confirm your signup",
    Text: "Enter your verification code: 123456",
    HTML: "<p>Verification code: 123456</p>",
  };
  assertExtracted(detail, "123456");
});

test("accepts the Atlas verification contract of six through ten digits", () => {
  for (const token of ["123456", "1234567890"]) {
    assertExtracted({ Text: `Your sign-in code is ${token}` }, token);
  }
});

test("uses the HTML body when Text is empty and decodes harmless markup", () => {
  assertExtracted({
    Text: "",
    HTML: "<p>Your one-time code is:</p><strong>12345678</strong>",
  }, "12345678");
});

test("rejects conflicting labeled tokens without disclosing either token", () => {
  assert.throws(
    () => mailpitOtpFromMessage({ Text: "Verification code: 123456; sign-in code: 654321" }),
    error => error.message === "local OTP message has conflicting labeled codes",
  );
});

test("rejects ambiguous unlabeled numeric content without disclosing it", () => {
  assert.throws(
    () => mailpitOtpFromMessage({ Text: "Reference 123456. Code reference 654321" }),
    error => error.message.startsWith("local OTP message did not contain one unambiguous code") &&
      !error.message.includes("123456") && !error.message.includes("654321") &&
      error.message.includes("standalone_digit_groups=2"),
  );
});

test("extracts a confirmation code using Supabase's confirmation template wording", () => {
  assertExtracted({
    Subject: "Confirm your signup",
    Text: "Your confirmation code is 246810. Enter it in Atlas to continue.",
    HTML: "<h2>Confirm your signup</h2><p>Your confirmation code is <strong>246810</strong>.</p>",
  }, "246810");
});

test("extracts a code when the email places the label after the digits", () => {
  assertExtracted({
    Text: "246810 is your email verification code.",
    HTML: "<p>246810 is your email verification code.</p>",
  }, "246810");
});

test("ignores numeric runs inside a confirmation URL when extracting the sole email code", () => {
  assertExtracted({
    Text: "Your Atlas access number is 135790. Open https://127.0.0.1:54321/auth/v1/verify?token=9876543210987654321098765432109876543210&type=signup.",
    HTML: "<p>Your Atlas access number is 135790.</p><a href=\"http://127.0.0.1:54321/auth/v1/verify?token=9876543210987654321098765432109876543210\">Confirm</a>",
  }, "135790");
});

test("a confirmation URL hash by itself is never treated as an OTP", () => {
  assert.throws(
    () => mailpitOtpFromMessage({
      Text: "Confirm using https://127.0.0.1:54321/auth/v1/verify?token=9876543210987654321098765432109876543210",
    }),
    error => error.message.startsWith("local OTP message did not contain one unambiguous code") &&
      !error.message.includes("9876543210987654321098765432109876543210") &&
      error.message.includes("standalone_digit_groups=0"),
  );
});
