# Builds the image. From the root of the repository:
#   docker buildx bake -f selfhost/docker-bake.hcl                 for this machine
#   IMAGE=ghcr.io/you/mitlist VERSION=1.2.3 PLATFORMS=linux/amd64,linux/arm64 \
#     docker buildx bake -f selfhost/docker-bake.hcl --push        to publish it
# The web app is built without API_BASE_URL, so it calls the address it is
# served from, and without the project's GlitchTip, feedback and Turnstile
# keys, so a self-host sends nothing to the project. Only the hosted service's
# build sets those (.forgejo/workflows/build-prod.yml).
variable "IMAGE" { default = "mitlist" }
variable "VERSION" { default = "local" }
variable "PLATFORMS" { default = "" }
variable "API_BASE_URL" { default = "" }
variable "GLITCHTIP_DSN" { default = "" }
variable "REQTRACK_APP_KEY" { default = "" }
variable "REQTRACK_URL" { default = "" }
variable "TURNSTILE_SITE_KEY" { default = "" }
variable "WEB_APP_URL" { default = "" }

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
  args = {
    ENVIRONMENT        = "production"
    API_BASE_URL       = API_BASE_URL
    GLITCHTIP_DSN      = GLITCHTIP_DSN
    REQTRACK_APP_KEY   = REQTRACK_APP_KEY
    REQTRACK_URL       = REQTRACK_URL
    TURNSTILE_SITE_KEY = TURNSTILE_SITE_KEY
    WEB_APP_URL        = WEB_APP_URL
  }
}

target "default" {
  inherits = ["_platforms"]
  context  = "selfhost"
  contexts = { api = "target:api", web = "target:web" }
  tags     = [for tag in tags(VERSION) : "${IMAGE}:${tag}"]
}
