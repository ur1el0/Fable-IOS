from fastapi import APIRouter, Request, Response
from fastapi.responses import HTMLResponse, JSONResponse, PlainTextResponse

from services import public_share

router = APIRouter()


@router.get("/.well-known/assetlinks.json", include_in_schema=False)
def android_asset_links():
    return JSONResponse(content=public_share.build_assetlinks_payload())


@router.get("/robots.txt", include_in_schema=False)
def robots_txt(request: Request):
    origin = public_share.resolve_public_origin(str(request.base_url))
    return PlainTextResponse(content=public_share.build_robots_txt(origin))


@router.get("/llms.txt", include_in_schema=False)
def llms_txt(request: Request):
    origin = public_share.resolve_public_origin(str(request.base_url))
    return PlainTextResponse(content=public_share.build_llms_txt(origin))


@router.get("/sitemap.xml", include_in_schema=False)
def sitemap_xml(request: Request):
    origin = public_share.resolve_public_origin(str(request.base_url))
    return Response(content=public_share.build_sitemap_xml(origin), media_type="application/xml")


@router.get("/s/{story_id}", include_in_schema=False)
def story_share_page(story_id: str, request: Request):
    origin = public_share.resolve_public_origin(str(request.base_url))
    status_code, html_body = public_share.render_story_share_html(story_id, origin)
    return HTMLResponse(content=html_body, status_code=status_code)


@router.get("/u/{handle}", include_in_schema=False)
def profile_share_page(handle: str, request: Request):
    origin = public_share.resolve_public_origin(str(request.base_url))
    status_code, html_body = public_share.render_profile_share_html(handle, origin)
    return HTMLResponse(content=html_body, status_code=status_code)
