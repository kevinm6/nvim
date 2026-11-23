function Image(image)
  if image.src:match("mermaid%-images[/\\]") then
    image.attributes["width"] = "85%"
    image.attributes["height"] = "80%"
  end
  return image
end