/// Unités de mesure supportées par Sore/AR.
enum MeasurementUnit {
  centimeters(id: 'cm', frSymbol: 'cm', enSymbol: 'cm'),
  meters(id: 'm', frSymbol: 'm', enSymbol: 'm'),
  inches(id: 'in', frSymbol: 'po', enSymbol: 'in'),
  feet(id: 'ft', frSymbol: 'pi', enSymbol: 'ft');

  const MeasurementUnit({
    required this.id,
    required this.frSymbol,
    required this.enSymbol,
  });

  final String id;
  final String frSymbol;
  final String enSymbol;

  /// Retrouve une unité depuis son identifiant persistant (`cm`, `m`, `in`, `ft`).
  static MeasurementUnit fromId(String? raw) {
    return MeasurementUnit.values.firstWhere(
      (unit) => unit.id == raw,
      orElse: () => MeasurementUnit.centimeters,
    );
  }

  /// Convertit une distance en mètres vers cette unité.
  double convertFromMeters(double meters) {
    switch (this) {
      case MeasurementUnit.centimeters:
        return meters * 100.0;
      case MeasurementUnit.meters:
        return meters;
      case MeasurementUnit.inches:
        return meters * 39.37007874;
      case MeasurementUnit.feet:
        return meters * 3.280839895;
    }
  }

  /// Retourne le symbole localisé (`cm`, `m`, `po`/`in`, `pi`/`ft`).
  String symbol({required bool isEnglish}) => isEnglish ? enSymbol : frSymbol;

  /// Formate une distance exprimée en mètres avec une précision adaptée à l'unité.
  String formatMeters(double meters, {required bool isEnglish}) {
    final value = convertFromMeters(meters);
    final decimals = switch (this) {
      MeasurementUnit.centimeters => value >= 100 ? 0 : 1,
      MeasurementUnit.meters => 2,
      MeasurementUnit.inches => 1,
      MeasurementUnit.feet => 2,
    };
    final formattedNumber = value.toStringAsFixed(decimals);
    final localizedNumber =
        isEnglish ? formattedNumber : formattedNumber.replaceAll('.', ',');
    return '$localizedNumber ${symbol(isEnglish: isEnglish)}';
  }
}
