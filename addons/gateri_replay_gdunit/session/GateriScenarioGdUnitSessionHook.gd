class_name GateriScenarioGdUnitSessionHook
extends GdUnitTestSessionHook
## A GdUnit4 session hook (GdUnit4 5.1 and later) that refuses a session without a fixed tick rate before any test runs.
## Register it in GdUnit4's settings (Session hooks) or list its path in the project's `gdunit4/hooks` setting.


func _init() -> void:
	super("Scenario fixed tick rate", "Refuses a session that did not declare the fixed rate scenario tapes replay at.")


func startup(_session: GdUnitTestSession) -> GdUnitResult:
	var refusal := GateriScenarioGdUnitSession.refusal()
	return GdUnitResult.error(refusal) if refusal != "" else GdUnitResult.success()


func shutdown(_session: GdUnitTestSession) -> GdUnitResult:
	return GdUnitResult.success()
