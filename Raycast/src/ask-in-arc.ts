import { getPreferenceValues, LaunchProps, showHUD } from "@raycast/api";
import { attempt } from "./components";
import { askInArc } from "./arc";

export default async function Command(props: LaunchProps<{ arguments: Arguments.AskInArc }>) {
  const prompt = props.arguments.prompt?.trim() || props.fallbackText?.trim() || "";
  const { send } = getPreferenceValues<Preferences.AskInArc>();
  await attempt("Couldn't open ⌘J", async () => {
    await askInArc(prompt, Boolean(send) && prompt.length > 0);
    if (!prompt) await showHUD("⌘J is open in Arc");
  });
}
