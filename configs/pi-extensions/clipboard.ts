/**
 * copy_to_clipboard: put text on the user's clipboard.
 *
 * Under pis the sandbox blocks pbcopy (macOS's pasteboard service), and the bash tool has no
 * terminal of its own, so the model can't copy anything. This tool sends the text from Pi's
 * process as an OSC 52 escape on Pi's terminal, which Rex (and most terminals) turn into a
 * clipboard write. It can only write: nothing here reads the clipboard back.
 */
import { Type } from "@earendil-works/pi-ai";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

const MAX_ENCODED = 100_000; // what Pi's own /copy sends at most over OSC 52

export default function (pi: ExtensionAPI) {
	pi.registerTool({
		name: "copy_to_clipboard",
		label: "Copy",
		description:
			"Copy text to the user's clipboard (write only). Use it when the user asks you to copy something, " +
			"instead of pbcopy, which doesn't work here. Up to about 70 KB of text.",
		parameters: Type.Object({
			text: Type.String({ description: "The exact text to put on the clipboard" }),
		}),
		async execute(_id, params) {
			const reply = (t: string) => ({ content: [{ type: "text" as const, text: t }], details: undefined });
			if (!process.stdout.isTTY) return reply("No terminal to copy through (Pi isn't running in a terminal).");
			const encoded = Buffer.from(params.text).toString("base64");
			if (encoded.length > MAX_ENCODED) return reply("Too long to copy (over about 70 KB). Save it to a file instead.");
			process.stdout.write(`\x1b]52;c;${encoded}\x07`);
			return reply(`Copied ${params.text.length} characters to the clipboard.`);
		},
	});
}
