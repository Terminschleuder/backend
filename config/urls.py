"""
URL configuration for the terminschleuder backend.

Routes:
    /admin/             — backoffice (custom AdminSite; anon -> /admin/login/)
    /api/auth/          — register / login / logout / me  (accounts)
    /api/              — events, venues, organizations, categories  (events)
    /api/              — cities  (locations)
    /api/ingestion/    — extractor surface: due sources, runs, observations
    /api/schema/       — OpenAPI 3 schema (drf-spectacular) + Swagger UI / ReDoc
    /media/            — uploaded media (served by Django when SERVE_MEDIA, default on)

The backoffice is mounted at ``/admin/`` (not ``/``) so the admin's built-in
catch-all view is confined to ``/admin/...`` and never swallows ``/media/...``
or ``/api/...``. The public site root (``/``) and legal/project pages are served
by the frontend behind the reverse proxy; hitting ``/`` on the backend directly
returns 404 rather than redirecting to login.
"""

from django.conf import settings
from django.urls import include, path
from django.views.static import serve
from drf_spectacular.views import (
    SpectacularAPIView,
    SpectacularRedocView,
    SpectacularSwaggerView,
)

from admin.admin_site import terminschleuder_admin

urlpatterns = [
    # Public API (read-only + auth + ingestion) + OpenAPI docs.
    path("api/auth/", include(("accounts.urls", "accounts"), namespace="accounts")),
    path("api/ingestion/", include(("events.ingestion_urls", "events"), namespace="ingestion")),
    path("api/", include(("events.urls", "events"), namespace="events")),
    path("api/", include(("locations.urls", "locations"), namespace="locations")),
    # OpenAPI 3 schema + docs UI (read-only GET; frontend codegens types from this).
    path("api/schema/", SpectacularAPIView.as_view(), name="schema"),
    path("api/schema/swagger-ui/", SpectacularSwaggerView.as_view(), name="swagger"),
    path("api/schema/redoc/", SpectacularRedocView.as_view(), name="redoc"),
]

# Serve uploaded media (event hero images). Controlled by SERVE_MEDIA (default:
# on) so the backend container can serve its media volume directly behind Caddy
# or standalone; set SERVE_MEDIA=False when a proxy/CDN serves /media/ itself.
# Listed before the admin routes so /media/... is matched here, not by a catch-all.
#
# NOTE: this wires django.views.static.serve directly instead of the
# django.conf.urls.static.static() helper — that helper silently returns no
# patterns unless DEBUG=True, which would 404 every hero image in production.
if settings.SERVE_MEDIA:
    urlpatterns += [
        path("media/<path:path>", serve, {"document_root": settings.MEDIA_ROOT}),
    ]

urlpatterns += [
    # Backoffice (custom AdminSite). Its built-in catch-all is confined to
    # /admin/... and cannot shadow /media/ or the API.
    path("admin/", terminschleuder_admin.urls),
]