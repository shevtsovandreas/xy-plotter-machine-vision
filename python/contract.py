"""Single source of scalar symbol names, types and ownership, also used by PLC packaging."""
def fields(**groups):
    return {name: kind for kind, names in groups.items() for name in names.split()}


INPUTS = fields(
    BOOL="Enable DetectEdge DetectCorner CornerSaved ResetTracking Clockwise Stationary PaperCornersValid",
    INT="State Mode Phase SearchIndex PaperCornerCount LastError",
    UDINT="RequestID",
    REAL="ActualX ActualY DirX DirY StepMM Tolerance ActiveX ActiveY C1X C1Y C2X C2Y C3X C3Y C4X C4Y")
OUTPUTS = fields(
    BOOL="Ready Error ResetTrackingAck PaperDetected EdgeDetected EdgeCentered CornerDetected CornerCentered TargetValid AllowTargets",
    UINT="Heartbeat", INT="Kind", UDINT="AckID ResultID FrameID SessionID",
    REAL="PoseX PoseY EdgeAngle OffsetX OffsetY TargetX TargetY TangentX TangentY OutX OutY Width Height CenterX CenterY Orientation")
NAMESPACE = "CODESYSSPV3/3S/IecVarAccess"
BASE = "|var|CODESYS Control for Raspberry Pi 64 SL.Application.Vision."
URL = "opc.tcp://127.0.0.1:4840"
