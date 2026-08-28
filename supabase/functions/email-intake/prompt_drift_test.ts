import { strictEqual } from "node:assert/strict";
import { PROMPT_TXT_PATH, rendered } from "./emit-prompt.ts";

Deno.test("committed prompt.txt matches prompt.ts", async () => {
  // If this fails the Mac extractor and the API extractor are sending different
  // instructions, which means the same email can yield different rows depending
  // on which path ran. Regenerate rather than editing the .txt.
  const onDisk = await Deno.readTextFile(PROMPT_TXT_PATH);
  strictEqual(onDisk, rendered());
});
