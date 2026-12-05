import { showHUD } from "@raycast/api";
import { focusedTab } from "./arc";

export async function frontTabOrSay() {
  const tab = await focusedTab();
  if (!tab) await showHUD("No tab in front in Arc");
  return tab;
}
