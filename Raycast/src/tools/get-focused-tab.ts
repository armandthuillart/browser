import { focusedTab } from "../arc";

/** The tab in front of Arc's front window, with its space. */
export default async function tool() {
  return (await focusedTab()) ?? "No tab is in front: Arc has no window open.";
}
