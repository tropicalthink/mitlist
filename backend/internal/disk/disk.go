// Package disk says how much room there is. On a self-host the database, the
// photos and the backups share one disk, and a database without room stops.
package disk

// Kept is the room photos never take: what is left belongs to the database, so
// people can go on with everything else while the owner makes room. It is the
// line at which the server page calls the disk full.
const Kept = 300 << 20
