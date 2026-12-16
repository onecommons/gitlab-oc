// The fork renames the site on the server (`_head.html.haml`); titles built in the
// browser read the name from there. GitLab is the fallback where a page has no head.
export const ocSiteName = () =>
  document.querySelector('meta[property="og:site_name"]')?.content || 'GitLab';
