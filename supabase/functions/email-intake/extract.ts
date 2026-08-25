// API-path extractor.
//
// This is the SECOND of the two extractor paths. The primary path — the one
// Josue chose and the one this repo verifies end to end — runs `claude -p` on
// his Mac against his Claude subscription and POSTs finished proposals to
// `mode: "propose"`. See tools/email-intake/.
//
// This path exists so the pipeline can run when the Mac is asleep, at the cost
// of API credits. It is wired, typechecked and exercised against a stub
// transport, but it has NOT been run against the live Anthropic API — there was
// no key in the build environment. Treat it as untested until someone sets
// ANTHROPIC_API_KEY and runs it once. Do not report it as verified.

import Anthropic from "@anthropic-ai/sdk";
import { z } from "zod";
import { zodOutputFormat } from "@anthropic-ai/sdk/helpers/zod";

import { EXTRACTION_TYPES, type Proposal, validateProposal } from "./contract.ts";
import { type EmailForPrompt, renderEmail, SYSTEM_PROMPT } from "./prompt.ts";

const ProposalSchema = z.object({
  type: z.enum(EXTRACTION_TYPES),
  title: z.string(),
  commit: z.record(z.string(), z.unknown()),
  detail: z.string().nullable(),
  assumed: z.array(z.string()),
  // looseObject, not object: Zod 4 strips unknown keys by default, which would
  // silently drop the email-only evidence fields (message_id, from, link).
  evidence: z.looseObject({
    quote: z.string(),
    page: z.number().nullable().optional(),
  }),
  confidence: z.number().min(0).max(1),
});

const BatchSchema = z.object({ proposals: z.array(ProposalSchema) });

export interface ExtractResult {
  proposals: Proposal[];
  model: string;
}

export async function extractViaApi(
  email: EmailForPrompt,
  opts: { apiKey: string; model?: string } ,
): Promise<ExtractResult> {
  const client = new Anthropic({ apiKey: opts.apiKey });

  const response = await client.messages.parse({
    model: opts.model ?? "claude-opus-5",
    max_tokens: 16000,
    system: SYSTEM_PROMPT,
    // Adaptive thinking is the current default for this model family; the old
    // budget_tokens form is rejected with a 400 on Opus 5.
    thinking: { type: "adaptive" },
    messages: [{ role: "user", content: renderEmail(email) }],
    output_config: { format: zodOutputFormat(BatchSchema) },
  });

  // Guard stop_reason before touching content. A refusal returns HTTP 200 with
  // no usable output, and reading parsed_output blindly would surface it as an
  // empty extraction — i.e. "this email implied nothing", which is a different
  // and wrong claim. If refusals ever appear in practice, the documented fix is
  // the server-side `fallbacks` parameter rather than a retry loop here.
  if (response.stop_reason === "refusal") {
    throw new Error(
      `extraction refused by the model (${response.stop_details?.category ?? "unknown"})`,
    );
  }

  const parsed = response.parsed_output;
  if (!parsed) throw new Error("structured output did not parse");

  return {
    proposals: parsed.proposals.map((p, i) => validateProposal(p, i)),
    model: response.model,
  };
}
