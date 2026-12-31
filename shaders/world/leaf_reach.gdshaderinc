// Streamed trees and the merged skyline hand over one 32 m tile at a time, on
// a ragged circle around the viewer rather than along the edge of a bay.
// x and y are the viewer's local position. z is 0 while nothing streams.
uniform vec3 eye = vec3(0.);

bool within_reach(vec2 middle, float reach) {
	return eye.z<.5 || distance(middle,eye.xy)<reach;
}

// Match Flora.reach().
float tile_reach(ivec2 tile) {
	return 400.+float((tile.x*73+tile.y*151)%97);
}

// Sunlit leaves look brighter and warmer than concrete under the same sky.
const vec3 LEAF_LIGHT = vec3(1.42,1.37,1.12);
