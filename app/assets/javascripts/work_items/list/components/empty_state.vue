<script>
import { GlButton, GlEmptyState } from '@gitlab/ui';
import { isLoggedIn } from '~/lib/utils/common_utils';
import { s__ } from '~/locale';

export default {
  name: 'EmptyState',
  components: {
    GlButton,
    GlEmptyState,
  },
  inject: ['canCreateProjects', 'newProjectPath', 'signInPath', 'isGroup'],
  props: {
    hasProjects: {
      type: Boolean,
      required: false,
      default: false,
    },
    hasEpicsFeature: {
      type: Boolean,
      required: false,
      default: false,
    },
  },
  data() {
    return {
      isLoggedIn: isLoggedIn(),
    };
  },
  computed: {
    showNewProjectButton() {
      return this.canCreateProjects && this.isGroup && !this.hasProjects;
    },
    title() {
      // Without epics, work items can only be created in a project, so explain why "New project" is the action
      return this.showNewProjectButton && !this.hasEpicsFeature
        ? s__('WorkItem|To create a work item, first create a project')
        : s__('WorkItem|Track bugs, plan features, and organize your efforts with work items');
    },
    description() {
      return this.showNewProjectButton && this.hasEpicsFeature
        ? s__(
            'WorkItem|Use epics to collaborate on ideas, solve problems, and plan work across this group. To track other work items, create a project.',
          )
        : s__(
            'WorkItem|Use work items (also known as tickets or stories on other platforms) to collaborate on ideas, solve problems, and plan your project.',
          );
    },
    newProjectButtonVariant() {
      // Without epics there is no "New item" button, so "New project" is the only action
      return this.hasEpicsFeature ? 'default' : 'confirm';
    },
  },
};
</script>

<template>
  <div data-testid="signed-in-empty-state-block">
    <gl-empty-state
      :title="title"
      :description="description"
      illustration-name="empty-issues-add-md"
      :primary-button-text="isLoggedIn ? undefined : __('Register / Sign In')"
      :primary-button-link="isLoggedIn ? undefined : signInPath"
      data-testid="issuable-empty-state"
    >
      <template v-if="isLoggedIn" #actions>
        <div class="gl-flex gl-justify-center gl-gap-3">
          <slot name="new-issue-button" />
          <gl-button
            v-if="showNewProjectButton"
            :href="newProjectPath"
            :variant="newProjectButtonVariant"
          >
            {{ __('New project') }}
          </gl-button>
        </div>
      </template>
    </gl-empty-state>
    <!-- OC Change: Jira promotion removed -->
  </div>
</template>
