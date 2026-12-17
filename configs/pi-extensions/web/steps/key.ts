/**
 * API keys from `pi-key` (configs/pi-key): Keychain on macOS, ~/.config/pi/keys on Linux, per
 * account ($PI_ACCOUNT). Read once per process; never put in the environment, so the model's
 * shell can't see them.
 */
import { execFileSync } from "node:child_process";

const cache = new Map<string, string | undefined>();

export function piKey(name: string): string | undefined {
	if (!cache.has(name)) {
		try {
			const v = execFileSync("pi-key", [name], { encoding: "utf8", timeout: 5000, stdio: ["ignore", "pipe", "ignore"] }).trim();
			cache.set(name, v || undefined);
		} catch {
			cache.set(name, undefined);
		}
	}
	return cache.get(name);
}
