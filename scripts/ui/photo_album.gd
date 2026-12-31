extends RefCounted

const DIRECTORY := "user://album"

static func photo_path(key:String) -> String:
	return DIRECTORY.path_join(key.replace("/", "-").validate_filename() + ".jpg")

static func capture(view:Viewport, overlay:CanvasLayer, key:String) -> bool:
	if DisplayServer.get_name() == "headless": return false
	if DirAccess.make_dir_recursive_absolute(DIRECTORY) != OK: return false
	overlay.hide()
	await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	overlay.show()
	if image == null or image.is_empty(): return false
	image.resize(640, maxi(1, roundi(640.0 * image.get_height() / image.get_width())), Image.INTERPOLATE_BILINEAR)
	return image.save_jpg(photo_path(key), 0.82) == OK

static func preview(key:String) -> TextureRect:
	var rect := TextureRect.new()
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var path := photo_path(key)
	if FileAccess.file_exists(path):
		var image := Image.load_from_file(path)
		if image and not image.is_empty():
			rect.texture = ImageTexture.create_from_image(image)
			rect.custom_minimum_size.y = 145
	return rect
