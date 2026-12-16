import { GlLink } from '@gitlab/ui';
import { mountExtended, shallowMountExtended } from 'helpers/vue_test_utils_helper';
import ContributionEvents from '~/contribution_events/components/contribution_events.vue';
import ContributionEventBase from '~/contribution_events/components/contribution_event/contribution_event_base.vue';
import ContributionEventCreated from '~/contribution_events/components/contribution_event/contribution_event_created.vue';
import ContributionEventPrivate from '~/contribution_events/components/contribution_event/contribution_event_private.vue';
import ContributionEventOcDeployed from 'oc/contribution_events/components/contribution_event_oc_deployed.vue';
import { OC_TARGET_TYPE_BLUEPRINT_DEPLOYMENT } from 'oc/contribution_events/constants';

const blueprint = { full_name: 'Onecommons / Minecraft', web_path: '/onecommons/minecraft' };

const deploymentEvent = (extra = {}) => ({
  action: 'created',
  created_at: '2026-12-15T12:00:00Z',
  author: { id: 1, name: 'Deployer', username: 'deployer', web_url: '/deployer' },
  target: { type: OC_TARGET_TYPE_BLUEPRINT_DEPLOYMENT, id: 7, web_url: '/root/dashboard' },
  resource_parent: { type: 'project', full_name: 'Administrator / Dashboard' },
  ...extra,
});

describe('ContributionEventOcDeployed', () => {
  let wrapper;

  const createComponent = (event) => {
    wrapper = mountExtended(ContributionEventOcDeployed, { propsData: { event } });
  };

  it('links the blueprint the viewer can read', () => {
    createComponent(deploymentEvent({ oc_blueprint: blueprint }));

    const link = wrapper.findAllComponents(GlLink).at(0);
    expect(link.attributes('href')).toBe(blueprint.web_path);
    expect(wrapper.text()).toContain(
      `Deployed ${blueprint.full_name} at Administrator / Dashboard.`,
    );
    expect(wrapper.findComponent(ContributionEventBase).props('iconName')).toBe('deployments');
  });

  it('says "a blueprint" for an event that names none', () => {
    createComponent(deploymentEvent());

    expect(wrapper.text()).toContain('Deployed a blueprint at Administrator / Dashboard.');
    expect(wrapper.findAllComponents(GlLink).wrappers.map((w) => w.text())).toEqual([
      'Administrator / Dashboard',
    ]);
  });
});

describe('ContributionEvents with an OC deployment', () => {
  it.each`
    description                     | event                                                 | expectedComponent
    ${'a deployment'}               | ${deploymentEvent()}                                  | ${ContributionEventOcDeployed}
    ${'another created event'}      | ${deploymentEvent({ target: { type: 'Milestone' } })} | ${ContributionEventCreated}
    ${'a private event, no target'} | ${{ action: 'private', created_at: '2026-12-15' }}    | ${ContributionEventPrivate}
  `('renders $description with its component', ({ event, expectedComponent }) => {
    const wrapper = shallowMountExtended(ContributionEvents, { propsData: { events: [event] } });

    expect(wrapper.findComponent(expectedComponent).props('event')).toEqual(event);
  });
});
