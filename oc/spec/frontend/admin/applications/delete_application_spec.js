import { GlModal, GlSprintf } from '@gitlab/ui';
import { shallowMount } from '@vue/test-utils';
import { nextTick } from 'vue';
import { setHTMLFixture, resetHTMLFixture } from 'helpers/fixtures';
import { stubComponent } from 'helpers/stub_component';
import DeleteApplication from '~/admin/applications/components/delete_application.vue';

const WARNING = 'The private user IDs of this application will be lost.';

describe('DeleteApplication', () => {
  let wrapper;

  const findWarning = () => wrapper.find('[data-testid="oc-warning"]');
  const destroy = async (id) => {
    document.getElementById(id).click();
    await nextTick();
  };

  beforeEach(() => {
    setHTMLFixture(`
      <button id="pairwise" class="js-application-delete-button" data-path="/1" data-name="One" data-oc-warning="${WARNING}"></button>
      <button id="ordinary" class="js-application-delete-button" data-path="/2" data-name="Two"></button>
    `);

    wrapper = shallowMount(DeleteApplication, {
      stubs: {
        GlModal: stubComponent(GlModal, { methods: { show: jest.fn() } }),
        GlSprintf,
      },
    });
  });

  afterEach(() => {
    resetHTMLFixture();
  });

  it('shows the warning only for the application that has one', async () => {
    await destroy('pairwise');
    expect(findWarning().text()).toBe(WARNING);

    await destroy('ordinary');
    expect(findWarning().exists()).toBe(false);
  });
});
