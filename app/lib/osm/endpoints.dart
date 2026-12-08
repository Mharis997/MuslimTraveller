/// Keyless OpenStreetMap service base URLs, primary first.
const osrmBases = [
  'https://router.project-osrm.org',
  'https://routing.openstreetmap.de/routed-car',
];
const overpassBases = [
  'https://overpass-api.de/api/interpreter',
  // Checked 2026-12-08: current data, CORS on; kumi served 6-month-old data or DB errors.
  'https://maps.mail.ru/osm/tools/overpass/api/interpreter',
  'https://overpass.kumi.systems/api/interpreter',
];
const photonBase = 'https://photon.komoot.io';
const nominatimBase = 'https://nominatim.openstreetmap.org';
const osmTileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
