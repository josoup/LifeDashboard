// Writes tools/email-intake/prompt.txt from SYSTEM_PROMPT.
//
// The Mac client is a Node script and cannot import a Deno module, but the two
// extractor paths MUST send the model identical instructions or they will
// quietly produce different rows from the same email. So prompt.ts stays the
// single source and the .txt is generated from it, with prompt_drift_test.ts
// failing the suite if the committed copy falls behind.
//
//   deno run --allow-write supabase/functions/email-intake/emit-prompt.ts

import { SYSTEM_PROMPT } from "./prompt.ts";

// Resolved from this module, not the cwd, so the drift test passes whether the
// suite runs from the repo root or from this directory.
export const PROMPT_TXT_PATH = new URL("../../../tools/email-intake/prompt.txt", import.meta.url)
  .pathname;

const banner =
  "# GENERATED FILE — do not edit.\n" +
  "# Source: supabase/functions/email-intake/prompt.ts\n" +
  "# Regenerate: deno run --allow-write supabase/functions/email-intake/emit-prompt.ts\n\n";

export const rendered = () => banner + SYSTEM_PROMPT + "\n";

if (import.meta.main) {
  await Deno.writeTextFile(PROMPT_TXT_PATH, rendered());
  console.log(`wrote ${PROMPT_TXT_PATH}`);
}
