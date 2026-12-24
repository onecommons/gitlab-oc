import Vue from 'vue';
import VueApollo from 'vue-apollo';
import { mountExtended } from 'helpers/vue_test_utils_helper';
import createMockApollo from 'helpers/mock_apollo_helper';
import waitForPromises from 'helpers/wait_for_promises';
import * as Sentry from '~/sentry/sentry_browser_wrapper';
import ExploreBlueprintsApp from 'oc/explore/blueprints/components/app.vue';
import BlueprintsListItem from 'oc/explore/blueprints/components/blueprints_list_item.vue';
import { createRouter, seedInitialBlueprints } from 'oc/explore/blueprints';
import { EXPLORE_BLUEPRINTS_TABS, VERIFIED_TAB } from 'oc/explore/blueprints/constants';
// The variables OC::Projects::ExploreBlueprintsCache fetches the pages with.
import initialVariables from '../../../../app/graphql/queries/explore_blueprints_initial_variables.json';

Vue.use(VueApollo);

describe('Explore blueprints embedded first pages', () => {
  let wrapper;
  let handler;

  const tabs = Object.keys(initialVariables);

  const data = {
    projects: {
      __typename: 'ProjectConnection',
      nodes: [
        {
          __typename: 'Project',
          id: 'gid://gitlab/Project/7',
          name: 'minecraft',
          nameWithNamespace: 'onecommons / blueprints / minecraft',
          fullPath: 'onecommons/blueprints/minecraft',
          avatarUrl: null,
          description: 'A Minecraft server.',
          topics: [],
          starCount: 3,
          blueprintDeploymentCount: 12,
          namespace: {
            __typename: 'Namespace',
            id: 'gid://gitlab/Group/2',
            fullName: 'onecommons / blueprints',
          },
        },
      ],
      pageInfo: {
        __typename: 'PageInfo',
        hasNextPage: false,
        hasPreviousPage: false,
        startCursor: 'start',
        endCursor: 'end',
      },
    },
  };

  const embedded = () =>
    JSON.stringify(Object.values(initialVariables).map((variables) => ({ variables, data })));

  const createComponent = async (initialData, tab = 'verified') => {
    handler = jest.fn().mockResolvedValue({ data });
    const apolloProvider = createMockApollo([[VERIFIED_TAB.query, handler]]);

    seedInitialBlueprints(apolloProvider.defaultClient, initialData);

    const router = createRouter('/explore/blueprints');
    await router.push({ name: tab });

    wrapper = mountExtended(ExploreBlueprintsApp, {
      apolloProvider,
      router,
      propsData: { initialSort: 'created_desc' },
    });
    await waitForPromises();
  };

  const findTiles = () => wrapper.findAllComponents(BlueprintsListItem);

  it('has a page for every tab', () => {
    expect(tabs).toEqual(EXPLORE_BLUEPRINTS_TABS.map(({ value }) => value));
  });

  // Fails if TabView's first request stops matching the cached page's
  // variables: the tab would then fall back to requesting it.
  it.each(tabs)('draws the %s tab without a request', async (tab) => {
    await createComponent(embedded(), tab);

    expect(handler).not.toHaveBeenCalled();
    expect(findTiles()).toHaveLength(1);
  });

  describe('when no first page is embedded', () => {
    it.each(tabs)('requests the %s tab with the same variables', async (tab) => {
      await createComponent(undefined, tab);

      expect(handler).toHaveBeenCalledWith(expect.objectContaining(initialVariables[tab]));
      expect(findTiles()).toHaveLength(1);
    });
  });

  it('reports an embedded page it cannot read, and requests the page', async () => {
    jest.spyOn(Sentry, 'captureException');

    await createComponent('{');

    expect(Sentry.captureException).toHaveBeenCalled();
    expect(handler).toHaveBeenCalled();
  });
});
