import { ocSiteName } from 'oc/lib/utils/site_name';

describe('ocSiteName', () => {
  afterEach(() => {
    document.head.replaceChildren();
  });

  describe('with the og:site_name tag the server renders', () => {
    beforeEach(() => {
      const meta = document.createElement('meta');
      meta.setAttribute('property', 'og:site_name');
      meta.setAttribute('content', 'Unfurl Cloud');
      document.head.append(meta);
    });

    it('returns the site name', () => {
      expect(ocSiteName()).toBe('Unfurl Cloud');
    });

    it('ends the repository page title with it', async () => {
      // title.js reads the name when it loads, so it is imported after the tag exists.
      const { setTitle } = await import('~/repository/utils/title');

      setTitle('/README.md', 'main', 'Project');

      expect(document.title).toBe('README.md · main · Project · Unfurl Cloud');
    });
  });

  describe('without the tag', () => {
    it('falls back to GitLab', () => {
      expect(ocSiteName()).toBe('GitLab');
    });
  });
});
