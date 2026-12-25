// The IDs match MapCompositionTest.hamburgGallery. The flat map and the
// two lighting modes use exactly the same camera at each location.
export const scenes = {
  streets: [
    ["st-georg", "St. Georg", "Hamburg-Mitte", "Häuserzeilen und Innenhöfe zwischen der Koppel und dem Ufer der Außenalster."],
    ["langenhorn", "Langenhorn", "Hamburg-Nord", "Am Fehnweg im Norden Hamburgs."],
    ["rahlstedt", "Rahlstedt", "Wandsbek", "Die Dächer am Pidder-Lüng-Weg in Rahlstedt."],
    ["rissen", "Rissen", "Altona", "Vom Ginsterstieg über die Häuser in Rissen."],
    ["marmstorf", "Marmstorf", "Harburg", "Wohnhäuser an der Straße Fernblick in Marmstorf."],
    ["hafencity", "HafenCity", "Hamburg-Mitte", "Backsteinspeicher und grüne Dächer am Wasser zwischen Pickhuben und St. Annenufer."],
    ["eimsbuettel", "Eimsbüttel", "Eimsbüttel", "Unterschiedliche Traufhöhen und Dachformen an der Osterstraße."],
    ["ottensen", "Ottensen", "Altona", "Ein langer Backsteinbau mit abgerundeter Ecke zwischen Ottenser Hauptstraße und Am Born."],
    ["sternschanze", "Sternschanze", "Altona", "Hinter der hellen Straßenfront öffnen sich die Innenhöfe des Viertels."],
    ["winterhude", "Winterhude", "Hamburg-Nord", "Moderne Glasfassaden neben Wohnhäusern am Poelchaukamp."],
    ["bergedorf", "Bergedorf", "Bergedorf", "Die Dächer am Wasser und der spitze Kirchturm am Bergedorfer Hafen."],
    ["harburg", "Harburg", "Harburg", "Ein Blick über den Marktplatz Sand und die dicht bebauten Straßen dahinter."],
    ["wandsbek", "Wandsbek", "Wandsbek", "Die großen Dachflächen am Wandsbeker Markt und die kleineren Häuser dahinter."],
    ["harvestehude", "Harvestehude", "Eimsbüttel", "Die gegenüberliegenden Fassaden am Eppendorfer Baum aus der Nähe."],
    ["altstadt", "Hamburg-Altstadt", "Hamburg-Mitte", "Glasfassaden und historische Häuser zwischen Brandstwiete und Großer Reichenstraße."],
    ["st-pauli", "St. Pauli", "Hamburg-Mitte", "Schmale Häuserzeilen und rote Dächer zwischen den Querstraßen."],
  ],
  overview: [
    ["innenstadt", "Innenstadt", "Alster und Elbe", "Vom Hafen über die Altstadt bis zur Außenalster. Hier zeigt die Karte vereinfachte Baukörper."],
    ["alster", "Außenalster", "Rotherbaum", "Die Uferlinie am Harvestehuder Weg und die Häuser zwischen Alster und Rotherbaum."],
    ["westen", "Hamburger Westen", "Eimsbüttel und Hoheluft", "Über den Dächern von Eimsbüttel. In der Nachtansicht zeichnen Lichtpunkte die Straßenzüge nach."],
    ["hamburg", "Hamburg", "Stadtgebiet", "Die Elbe, das Hafenbecken und die Straßen zwischen Altona und Wandsbek."],
    ["region", "Norddeutschland", "Region", "Hamburg zwischen Elbmündung, Lübeck und Lüneburg. Im Nachtmodus sind die größten Städte gut zu erkennen."],
  ],
  globe: [
    ["globus", "Europa und Afrika", "Globus", "Die Sahara, das Mittelmeer und die Küsten Europas. Bei Nacht tritt das beleuchtete Niltal hervor."],
    ["europa", "Europa", "Nähere Ansicht", "Vom Nordatlantik bis zum Schwarzen Meer. Die Erdkugel füllt beim Zoomen den Bildausschnitt."],
    ["asien", "Asien und Australien", "Globus", "Zwischen Indien und dem Pazifik liegen die Inseln Südostasiens. Australien ist am unteren Rand zu sehen."],
    ["amerika", "Nord- und Südamerika", "Globus", "Blick über die Karibik. Bei Nacht fällt die dichte Besiedlung im Osten Nordamerikas auf."],
  ],
};

export const images = Object.entries(scenes).flatMap(([group, entries]) =>
  entries.map(([id, title, region, text], index) => ({
    id, title, region, text, index, group,
    hasFlat: group === "streets" || ["innenstadt", "alster", "westen"].includes(id),
  })),
);

export const modeLabels = { day: "Tag", night: "Nacht", flat: "Ohne 3D" };
export const slugs = { day: "tag", night: "nacht", flat: "ohne-3d" };
export const urlFor = (id, mode, compare) =>
  "#" + id + "/" + slugs[mode] + (compare ? "/vergleich" : "");
export const source = (id, mode) => "media/" + id + "-" + mode + ".webp";
