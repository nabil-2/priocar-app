/// Body finishes in sRGB. Names are persistent preference keys and asset suffixes.
/// The first finish of each model is the original colour baked into the mesh.
enum VehiclePaint {
  black('Schwarz', 0x14161b),
  white('Weiß', 0xf3f5f9),
  silver('Silber', 0xbbc4d0),
  graphite('Graphit', 0x74797d),
  carbon('Carbon', 0x2b3038),
  blue('Blau', 0x1871c4),
  ocean('Tiefblau', 0x1664b1),
  navy('Nachtblau', 0x14366a),
  red('Rot', 0xed1120),
  wine('Bordeaux', 0x981c36),
  yellow('Gelb', 0xffc312),
  green('Grün', 0x087952),
  lime('Limette', 0x80d62c),
  sand('Sand', 0xd6bb92),
  purple('Violett', 0x8741b9);

  const VehiclePaint(this.label, this.rgb);
  final String label;
  final int rgb;

  static const catalog = <String, List<VehiclePaint>>{
    'gt3rs': [white, black, red, blue, yellow, lime],
    'spider': [red, black, white, blue, yellow, green],
    'lc70': [sand, black, white, red, ocean, green],
    'g63': [graphite, black, white, red, blue, green],
    's63': [silver, black, white, wine, navy, green],
    'bodo': [carbon, silver, white, wine, blue, green],
    'rs3': [lime, black, white, red, blue, purple],
    'rs6': [ocean, black, white, red, silver, green],
    'rs7': [purple, black, white, red, blue, green],
    'golf6r': [blue, black, white, red, silver, green],
  };

  String assetName(String id) =>
      catalog[id]!.first == this ? '$id.webp' : '$id-$name.webp';
}
