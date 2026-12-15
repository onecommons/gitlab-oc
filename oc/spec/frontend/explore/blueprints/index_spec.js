import Vue from 'vue';
import VueApollo from 'vue-apollo';
import { mountExtended } from 'helpers/vue_test_utils_helper';
import createMockApollo from 'helpers/mock_apollo_helper';
import waitForPromises from 'helpers/wait_for_promises';
import * as Sentry from '~/sentry/sentry_browser_wrapper';
import ExploreBlueprintsApp from 'oc/explore/blueprints/components/app.vue';
import BlueprintsListItem from 'oc/explore/blueprints/components/blueprints_list_item.vue';
import { createRouter, seedInitialBlueprints } from 'oc/explore/blueprints';
import { VERIFIED_TAB } from 'oc/explore/blueprints/constants';
// The variables OC::Projects::ExploreBlueprintsCache fetches the page with.
import variables from '../../../../app/graphql/queries/explore_blueprints_initial_variables.json';

Vue.use(VueApollo);

describe('Explore blueprints embedded first page', () => {
  let wrapper;
  let handler;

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

  const createComponent = async (initialData) => {
    handler = jest.fn().mockResolvedValue({ data });
    const apolloProvider = createMockApollo([[VERIFIED_TAB.query, handler]]);

    seedInitialBlueprints(apolloProvider.defaultClient, initialData);

    wrapper = mountExtended(ExploreBlueprintsApp, {
      apolloProvider,
      router: createRouter('/explore/blueprints'),
      propsData: { initialSort: 'created_desc' },
    });
    await waitForPromises();
  };

  const findTiles = () => wrapper.findAllComponents(BlueprintsListItem);

  // Fails if TabView's first request stops matching the cached page's
  // variables: the tab would then fall back to requesting it.
  it('draws the Verified tab without a request', async () => {
    await createComponent(JSON.stringify({ variables, data }));

    expect(handler).not.toHaveBeenCalled();
    expect(findTiles()).toHaveLength(1);
  });

  describe('when no first page is embedded', () => {
    beforeEach(async () => {
      await createComponent(undefined);
    });

    it('requests the page with the same variables', () => {
      expect(handler).toHaveBeenCalledWith(expect.objectContaining(variables));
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
