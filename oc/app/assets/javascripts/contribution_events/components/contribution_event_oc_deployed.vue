<script>
import { GlLink, GlSprintf } from '@gitlab/ui';
import { VARIANT_DEFAULT } from '~/contribution_events/constants';
import { isValidVariant } from '~/contribution_events/utils';
import ContributionEventBase from '~/contribution_events/components/contribution_event/contribution_event_base.vue';
import ResourceParentLink from '~/contribution_events/components/resource_parent_link.vue';

export default {
  name: 'ContributionEventOcDeployed',
  components: { ContributionEventBase, GlLink, GlSprintf, ResourceParentLink },
  props: {
    event: {
      type: Object,
      required: true,
    },
    variant: {
      type: String,
      required: false,
      default: VARIANT_DEFAULT,
      validator: isValidVariant,
    },
  },
  computed: {
    // Absent unless the viewer can read the blueprint.
    blueprint() {
      return this.event.oc_blueprint;
    },
  },
};
</script>

<template>
  <contribution-event-base :event="event" :variant="variant" icon-name="deployments">
    <gl-sprintf
      :message="s__('UnfurlActivity|Deployed %{blueprintLink} at %{resourceParentLink}.')"
    >
      <template #blueprintLink>
        <span class="gl-font-normal">
          <gl-link v-if="blueprint" :href="blueprint.web_path">{{ blueprint.full_name }}</gl-link>
          <template v-else>{{ s__('UnfurlActivity|a blueprint') }}</template>
        </span>
      </template>
      <template #resourceParentLink>
        <span class="gl-font-normal">
          <resource-parent-link :event="event" />
        </span>
      </template>
    </gl-sprintf>
  </contribution-event-base>
</template>
