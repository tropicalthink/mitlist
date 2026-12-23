# Builds the self-host image. From the root of the repository:
#   docker buildx bake -f selfhost/docker-bake.hcl                 for this machine
#   IMAGE=ghcr.io/you/mitlist VERSION=1.2.3 PLATFORMS=linux/amd64,linux/arm64 \
#     docker buildx bake -f selfhost/docker-bake.hcl --push        to publish it
# The web app is built without API_BASE_URL, so it calls the address it is
# served from, and without the project's GlitchTip, feedback and Turnstile
# keys, so a self-host sends nothing to the project.
variable "IMAGE" { default = "mitlist" }
variable "VERSION" { default = "local" }
variable "PLATFORMS" { default = "" }

function "tags" {
  params = [version]
  result = length(regexall("^[0-9]+\\.[0-9]+\\.[0-9]+$", version)) == 0 ? [version] : [
    version, join(".", slice(split(".", version), 0, 2)), "latest"
  ]
}

target "_platforms" {
  platforms = PLATFORMS == "" ? [] : split(",", PLATFORMS)
}

target "api" {
  inherits   = ["_platforms"]
  context    = "backend"
  dockerfile = "Dockerfile.prod"
  args       = { VERSION = VERSION }
}

target "web" {
  inherits   = ["_platforms"]
  context    = "frontend"
  dockerfile = "Dockerfile.prod"
  args       = { ENVIRONMENT = "production" }
}

target "default" {
  inherits = ["_platforms"]
  context  = "selfhost"
  contexts = { api = "target:api", web = "target:web" }
  tags     = [for tag in tags(VERSION) : "${IMAGE}:${tag}"]
}
