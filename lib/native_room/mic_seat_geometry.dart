/// Shared display geometry for the in-app review and the native room.
/// The featured seat is separate only in the nine-seat mode. The other
/// layouts count seat 01 inside the full rows, preserving its room role.
class MicSeatGeometry {
  const MicSeatGeometry(this.count)
    : assert(count == 9 || count == 15 || count == 20);

  final int count;
  bool get separateFirstSeat => count == 9;
  int get columns => separateFirstSeat ? 4 : 5;
  int get firstGridSeat => separateFirstSeat ? 2 : 1;
  int get rows => (count - firstGridSeat + 1) ~/ columns;

  double portraitDiameter(double cellWidth) =>
      (cellWidth - 9).clamp(0.0, 64.0).toDouble();
}
