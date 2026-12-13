const OTP_LENGTH = /^[0-9]{6,10}$/;

function stringBody(value) {
  return typeof value === "string" ? value : "";
}

function htmlText(value) {
  return stringBody(value)
    .replace(/<\s*br\s*\/?>/gi, "\n")
    .replace(/<\s*\/\s*(p|div|tr|li|h[1-6])\s*>/gi, "\n")
    .replace(/<[^>]*>/g, " ")
    .replace(/&nbsp;/gi, " ")
    .replace(/&#0*39;|&apos;/gi, "'")
    .replace(/&quot;/gi, '"')
    .replace(/&amp;/gi, "&")
    .replace(/&#x([0-9a-f]+);/gi, (_, hex) => String.fromCodePoint(parseInt(hex, 16)))
    .replace(/&#([0-9]+);/g, (_, dec) => String.fromCodePoint(parseInt(dec, 10)));
}

export function mailpitMessageHasRecipient(message, recipient) {
  const expected = String(recipient || "").trim().toLowerCase();
  if (!expected || !message || typeof message !== "object") return false;
  const addresses = [];
  const collect = value => {
    if (typeof value === "string") addresses.push(value);
    else if (Array.isArray(value)) value.forEach(collect);
    else if (value && typeof value === "object") {
      for (const key of ["Address", "address", "Email", "email"]) {
        if (typeof value[key] === "string") addresses.push(value[key]);
      }
    }
  };
  collect(message.To ?? message.to ?? message.Recipients ?? message.recipients);
  return addresses.some(address => address.trim().toLowerCase() === expected);
}

export function mailpitOtpFromMessage(detail) {
  if (!detail || typeof detail !== "object") throw new Error("local OTP message format is unsupported");
  const bodies = [stringBody(detail.Text), stringBody(detail.text), htmlText(detail.HTML), htmlText(detail.html)]
    .filter(Boolean);
  if (!bodies.length) throw new Error("local OTP message body is unavailable");

  const labeled = new Set();
  const beforeLabel = /(?:verification|confirmation|sign[ -]?in|one[ -]?time|login|email)?\s*(?:verification\s+)?code\s*(?:is\s*)?[:：-]?\s*([0-9]{6,10})\b/gi;
  const afterLabel = /\b([0-9]{6,10})\s+is\s+(?:your\s+)?(?:verification|confirmation|sign[ -]?in|one[ -]?time|login|email)\s+(?:verification\s+)?code\b/gi;
  for (const body of bodies) {
    for (const match of body.matchAll(/\b[0-9]{6,10}\b/g)) standaloneGroups.add(match[0]);
    for (const match of body.matchAll(afterLabel)) labeled.add(match[1]);
  }
  if (labeled.size === 1) return [...labeled][0];
  if (labeled.size > 1) throw new Error("local OTP message has conflicting labeled codes");

  const candidates = new Set();
  for (const body of bodies) {
    const withoutUrls = body.replace(/(?:https?:\/\/|www\.)[^\s<>"')]+/gi, " ");
    for (const match of withoutUrls.matchAll(/\b[0-9]{6,10}\b/g)) candidates.add(match[0]);
  }
  if (candidates.size === 1) return [...candidates][0];
  const textBodyPresent = Boolean(stringBody(detail.Text) || stringBody(detail.text));
  const htmlBodyPresent = Boolean(stringBody(detail.HTML) || stringBody(detail.html));
  const withoutUrls = bodies.map(body => body.replace(/(?:https?:\/\/|www\.)[^\s<>"')]+/gi, " "));
  const standaloneGroups = new Set();
  for (const body of withoutUrls) {
    for (const match of body.matchAll(/\\b[0-9]{6,10}\\b/g)) standaloneGroups.add(match[0]);
  }
  const hasCodeLabel = withoutUrls.some(body => /(?:verification|confirmation|sign[ -]?in|one[ -]?time|login|email)?\s*(?:verification\s+)?code\b/i.test(body));
  const hasUrl = bodies.some(body => /https?:\/\//i.test(body));
  throw new Error("local OTP message did not contain one unambiguous code " +
    `(text_body=${textBodyPresent},html_body=${htmlBodyPresent},code_label=${hasCodeLabel},url=${hasUrl},standalone_digit_groups=${standaloneGroups.size})`);
}
