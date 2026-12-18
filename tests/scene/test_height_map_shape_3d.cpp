/**************************************************************************/
/*  test_height_map_shape_3d.cpp                                          */
/**************************************************************************/
/*                         This file is part of:                          */
/*                             GODOT ENGINE                               */
/*                        https://godotengine.org                         */
/**************************************************************************/
/* Copyright (c) 2014-present Godot Engine contributors (see AUTHORS.md). */
/* Copyright (c) 2007-2014 Juan Linietsky, Ariel Manzur.                  */
/*                                                                        */
/* Permission is hereby granted, free of charge, to any person obtaining  */
/* a copy of this software and associated documentation files (the        */
/* "Software"), to deal in the Software without restriction, including    */
/* without limitation the rights to use, copy, modify, merge, publish,    */
/* distribute, sublicense, and/or sell copies of the Software, and to     */
/* permit persons to whom the Software is furnished to do so, subject to  */
/* the following conditions:                                              */
/*                                                                        */
/* The above copyright notice and this permission notice shall be         */
/* included in all copies or substantial portions of the Software.        */
/*                                                                        */
/* THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,        */
/* EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF     */
/* MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. */
/* IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY   */
/* CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT,   */
/* TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE      */
/* SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.                 */
/**************************************************************************/

#include "tests/test_macros.h"

TEST_FORCE_LINK(test_height_map_shape_3d)

#ifndef PHYSICS_3D_DISABLED

#include "core/io/image.h"
#include "scene/resources/3d/height_map_shape_3d.h"
#include "scene/resources/mesh.h"

namespace TestHeightMapShape3D {

TEST_CASE("[SceneTree][HeightMapShape3D] Constructor") {
	Ref<HeightMapShape3D> height_map_shape = memnew(HeightMapShape3D);
	CHECK(height_map_shape->get_map_width() == 2);
	CHECK(height_map_shape->get_map_depth() == 2);
	CHECK(height_map_shape->get_map_data().size() == 4);
	CHECK(height_map_shape->get_min_height() == 0.0);
	CHECK(height_map_shape->get_max_height() == 0.0);
}

TEST_CASE("[SceneTree][HeightMapShape3D] set_map_width and get_map_width") {
	Ref<HeightMapShape3D> height_map_shape = memnew(HeightMapShape3D);
	height_map_shape->set_map_width(10);
	CHECK(height_map_shape->get_map_width() == 10);
}

TEST_CASE("[SceneTree][HeightMapShape3D] set_map_depth and get_map_depth") {
	Ref<HeightMapShape3D> height_map_shape = memnew(HeightMapShape3D);
	height_map_shape->set_map_depth(15);
	CHECK(height_map_shape->get_map_depth() == 15);
}

TEST_CASE("[SceneTree][HeightMapShape3D] set_map_data and get_map_data") {
	Ref<HeightMapShape3D> height_map_shape = memnew(HeightMapShape3D);
	Vector<real_t> map_data;
	map_data.push_back(1.0);
	map_data.push_back(2.0);
	height_map_shape->set_map_data(map_data);
	CHECK(height_map_shape->get_map_data().size() == 4.0);
	CHECK(height_map_shape->get_map_data()[0] == 0.0);
	CHECK(height_map_shape->get_map_data()[1] == 0.0);
}

TEST_CASE("[SceneTree][HeightMapShape3D] get_min_height") {
	Ref<HeightMapShape3D> height_map_shape = memnew(HeightMapShape3D);
	height_map_shape->set_map_width(3);
	height_map_shape->set_map_depth(1);
	height_map_shape->set_map_data(Vector<real_t>{ 1.0, 2.0, 0.5 });
	CHECK(height_map_shape->get_min_height() == 0.5);
}

TEST_CASE("[SceneTree][HeightMapShape3D] get_max_height") {
	Ref<HeightMapShape3D> height_map_shape = memnew(HeightMapShape3D);
	height_map_shape->set_map_width(3);
	height_map_shape->set_map_depth(1);
	height_map_shape->set_map_data(Vector<real_t>{ 1.0, 2.0, 0.5 });
	CHECK(height_map_shape->get_max_height() == 2.0);
}

TEST_CASE("[SceneTree][HeightMapShape3D] update_map_data_from_image") {
	// Create a HeightMapShape3D instance.
	Ref<HeightMapShape3D> height_map_shape = memnew(HeightMapShape3D);

	// Create a mock image with FORMAT_R8 and set its data.
	Vector<uint8_t> image_data;
	image_data.push_back(0);
	image_data.push_back(128);
	image_data.push_back(255);
	image_data.push_back(64);

	Ref<Image> image = memnew(Image);
	image->set_data(2, 2, false, Image::FORMAT_R8, image_data);

	height_map_shape->update_map_data_from_image(image, 0.0, 10.0);

	// Check the map data.
	Vector<real_t> expected_map_data = { 0.0, 5.0, 10.0, 2.5 };
	Vector<real_t> actual_map_data = height_map_shape->get_map_data();
	real_t tolerance = 0.1;

	for (int i = 0; i < expected_map_data.size(); ++i) {
		CHECK(Math::abs(actual_map_data[i] - expected_map_data[i]) < tolerance);
	}

	// Check the min and max heights.
	CHECK(height_map_shape->get_min_height() == 0.0);
	CHECK(height_map_shape->get_max_height() == 10.0);
}

TEST_CASE("[SceneTree][HeightMapShape3D] Surface arrays share the shape's grid and diagonal") {
	Ref<HeightMapShape3D> shape = memnew(HeightMapShape3D);
	shape->set_map_width(3);
	shape->set_map_data(Vector<real_t>{ 0, 2, 4, -1, 1, 3 });

	const Array arrays = shape->get_terrain_mesh_arrays();
	REQUIRE(arrays.size() == Mesh::ARRAY_MAX);
	const Vector<Vector3> vertices = arrays[Mesh::ARRAY_VERTEX];
	const Vector<Vector3> normals = arrays[Mesh::ARRAY_NORMAL];
	const Vector<Vector2> uvs = arrays[Mesh::ARRAY_TEX_UV];
	const Vector<int32_t> indices = arrays[Mesh::ARRAY_INDEX];
	REQUIRE(vertices.size() == 6);
	REQUIRE(normals.size() == 6);
	REQUIRE(uvs.size() == 6);
	CHECK(vertices[0] == Vector3(-1, 0, -0.5));
	CHECK(vertices[5] == Vector3(1, 3, 0.5));
	CHECK(uvs[0] == Vector2(0, 0));
	CHECK(uvs[5] == Vector2(1, 1));
	for (const Vector3 &normal : normals) {
		CHECK(normal.is_equal_approx(Vector3(-2, 1, 1).normalized()));
	}
	const Vector<int32_t> expected = { 0, 1, 3, 3, 1, 4, 1, 2, 4, 4, 2, 5 };
	CHECK(indices == expected);
}

TEST_CASE("[SceneTree][HeightMapShape3D] Overlapping tiles agree on nonlinear shared boundaries") {
	Ref<HeightMapShape3D> shape = memnew(HeightMapShape3D);
	shape->set_map_width(3);
	shape->set_map_data(Vector<real_t>{ 0, 1, 4, 1, 2, 5 });
	const Array left = shape->get_terrain_mesh_arrays(Rect2i(0, 0, 2, 2));
	const Array right = shape->get_terrain_mesh_arrays(Rect2i(1, 0, 2, 2));
	REQUIRE(left.size() == Mesh::ARRAY_MAX);
	REQUIRE(right.size() == Mesh::ARRAY_MAX);
	for (int i = 0; i < 4; i += 2) {
		for (int slot : { Mesh::ARRAY_VERTEX, Mesh::ARRAY_NORMAL, Mesh::ARRAY_TEX_UV }) {
			CHECK(left[slot].get(i + 1) == right[slot].get(i));
		}
	}
	ERR_PRINT_OFF;
	CHECK(shape->get_terrain_mesh_arrays(Rect2i(-1, 0, 2, 2)).is_empty());
	CHECK(shape->get_terrain_mesh_arrays(Rect2i(0, 0, INT32_MAX, 2)).is_empty());
	CHECK(shape->get_terrain_mesh_arrays(Rect2i(1, 0, 1, 2)).is_empty());
	ERR_PRINT_ON;
}

TEST_CASE("[SceneTree][HeightMapShape3D] Omit triangles touching holes and skip degenerate grids") {
	Ref<HeightMapShape3D> shape = memnew(HeightMapShape3D);
	shape->set_map_data(Vector<real_t>{ 0, 1, 2, Math::NaN });
	const Array arrays = shape->get_terrain_mesh_arrays();
	REQUIRE(arrays.size() == Mesh::ARRAY_MAX);
	const Vector<int32_t> indices = arrays[Mesh::ARRAY_INDEX];
	const Vector<int32_t> expected = { 0, 1, 2 };
	CHECK(indices == expected);
	const Vector<Vector3> vertices = arrays[Mesh::ARRAY_VERTEX];
	const Vector<Vector3> normals = arrays[Mesh::ARRAY_NORMAL];
	for (const Vector3 &vertex : vertices) {
		CHECK(vertex.is_finite());
	}
	for (const Vector3 &normal : normals) {
		CHECK(normal.is_finite());
	}
	shape->set_map_data(Vector<real_t>{ 1, Math::NaN, 1, 1 });
	CHECK(shape->get_terrain_mesh_arrays().is_empty());
	shape->set_map_depth(1);
	CHECK(shape->get_terrain_mesh_arrays().is_empty());
}

} // namespace TestHeightMapShape3D

#endif // PHYSICS_3D_DISABLED
