import Vue from 'vue';
import VueRouter from 'vue-router';
import VueApollo from 'vue-apollo';
import { initVueApp } from '~/lib/utils/vue3compat/init_vue_app';
import createDefaultClient from '~/lib/graphql';
import { convertObjectPropsToCamelCase } from '~/lib/utils/common_utils';
import * as Sentry from '~/sentry/sentry_browser_wrapper';
import blueprintsQuery from '../../../../graphql/queries/explore_blueprints.query.graphql';
import ExploreBlueprintsApp from './components/app.vue';
import { EXPLORE_BLUEPRINTS_TABS } from './constants';

Vue.use(VueRouter);

export const createRouter = (basePath) =>
  new VueRouter({
    routes: [
      { name: 'root', path: '/', component: ExploreBlueprintsApp },
      ...EXPLORE_BLUEPRINTS_TABS.map(({ value }) => ({
        name: value,
        path: `/${value}`,
        component: ExploreBlueprintsApp,
      })),
    ],
    mode: 'history',
    base: basePath,
  });

// The server embeds each tab's first page for anonymous visitors.
// Written under the variables it was fetched with, it's only used when they
// match TabView's request, so a mismatch means a request, not wrong tiles.
export const seedInitialBlueprints = (client, initialData) => {
  if (!initialData) return;

  try {
    JSON.parse(initialData).forEach(({ variables, data }) => {
      client.writeQuery({ query: blueprintsQuery, variables, data });
    });
  } catch (error) {
    Sentry.captureException(error);
  }
};

export const initExploreBlueprints = () => {
  const el = document.getElementById('js-oc-explore-blueprints');

  if (!el) return null;

  const { basePath, initialSort, initialData } = convertObjectPropsToCamelCase(el.dataset);
  const apolloProvider = new VueApollo({ defaultClient: createDefaultClient() });

  seedInitialBlueprints(apolloProvider.defaultClient, initialData);

  return initVueApp({
    el,
    router: createRouter(basePath),
    apolloProvider,
    name: 'ExploreBlueprintsRoot',
    component: ExploreBlueprintsApp,
    props: { initialSort },
  });
};
