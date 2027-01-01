export const title = "DesktopRenamer space observation fence";

export const state = (vars) =>
  Object.values(vars.confirmedSpace).some((space) => space !== "no-live")
    ? "Destination confirmed"
    : "No confirmed destination";

export const step = (action) => {
  const name = String(action);
  if (name.startsWith("BeginSwitch")) return "A new switch begins";
  if (name.startsWith("Confirm")) return "The destination is confirmed";
  if (name.startsWith("Invalidate")) return "The confirmation is invalidated";
  if (name.startsWith("ClearForExternalObservation")) return "A different live Space is observed";
  return "The system waits";
};
