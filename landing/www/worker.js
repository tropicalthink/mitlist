// www.mitlist.me has no site of its own: every address goes to the same one on mitlist.me.
export default {
  fetch(request) {
    const url = new URL(request.url);
    return Response.redirect(`https://mitlist.me${url.pathname}${url.search}`, 301);
  },
};
