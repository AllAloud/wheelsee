# ADR 0006: Automatic verified profile choice, never automatic trust
Status: proposed and first implementation staged; native/hardware qualification pending.

Allow separate attended profiles for the same selected mouse when native direct
and Options+ modes differ. Select a compatible existing profile on verified
driver epoch change, discard volatile correlation and require fresh matching
input. Generic mice remain independent; unknown drivers or devices do not
silently inherit trust. Keep feature toggles independent, preserve user intent,
and default experimental vertical compatibility off. No automatic calibration
or broad remapping. Future onboarding can safely observe device/driver evidence
without intercepting input; not claimed in this candidate. Physical acceptance
and publication are separate decisions.
