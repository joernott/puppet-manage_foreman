# frozen_string_literal: true

module PuppetX
  module ManageForeman
    # Operating systems and what provisioning needs: architectures, media,
    # partition tables and templates.
    module Specs
      define(:foremanapi_operatingsystem,
             resource: 'operatingsystems',
             precedence: 0,
             summary: 'Manages a Foreman operating system.',
             desc: "The title is the operating system's title, which Foreman takes from the description: " \
                   'the provider stores the title as description. Other resources refer to the operating system by this title. ' \
                   "Foreman's own `name` field (e.g. `Debian`) is `os_name`.",
             example: <<~EX,
               foremanapi_operatingsystem { 'Debian 13':
                 os_name                => 'Debian',
                 major                  => '13',
                 family                 => 'Debian',
                 release_name           => 'trixie',
                 password_hash          => 'SHA512',
                 architectures          => ['x86_64'],
                 ptables                => ['Preseed default'],
                 provisioning_templates => ['Preseed default', 'Preseed default finish'],
               }
             EX
             attributes: {
               os_name: { field: 'name', desc: "Foreman's name of the operating system, e.g. `Debian`. Required when creating." },
               major: { desc: 'Major version, required when creating.' },
               minor: { desc: 'Minor version.' },
               family: { puppet: "Optional[#{enum(OS_FAMILIES)}]", desc: 'Operating system family, required when creating.' },
               release_name: { desc: 'Release name, e.g. `bookworm`.' },
               password_hash: { puppet: 'Optional[Enum[MD5, SHA256, SHA512, Base64, Base64-Windows]]', desc: 'Hash function of root passwords.' },
               architectures: {
                 type: :entity_list, resource: 'architectures', association: true,
                 desc: 'Architectures of the operating system.',
               },
               media: { type: :entity_list, resource: 'media', field: 'medium_ids', association: true, desc: 'Installation media.' },
               ptables: { type: :entity_list, resource: 'ptables', association: true, desc: 'Partition tables.' },
               provisioning_templates: {
                 type: :entity_list, resource: 'provisioning_templates', association: true,
                 desc: 'Provisioning templates. Foreman stores the association once, so declare it either here or on the template, or identically on both sides.',
               },
               parameters: parameters('os_parameters_attributes'),
             })

      define(:foremanapi_os_default_template,
             resource: 'os_default_templates',
             identity: %i[operatingsystem template_kind],
             title: '%{operatingsystem}/%{template_kind}',
             scope: { 'operatingsystem_id' => :operatingsystem },
             summary: 'Sets the default template of a kind for an operating system.',
             desc: 'The title is `operating system title/template kind`.',
             example: <<~EX,
               foremanapi_os_default_template { 'Debian 13/provision':
                 provisioning_template => 'Preseed default',
               }
             EX
             title_patterns: [
               { pattern: '%r{\A\[(?<connection>[a-z0-9_]+)\] (?<operatingsystem>.+)/(?<template_kind>[^/]+)\z}m', desc: '[connection] operatingsystem/template_kind' },
               { pattern: '%r{\A(?<operatingsystem>.+)/(?<template_kind>[^/]+)\z}m', desc: 'operatingsystem/template_kind' },
             ],
             attributes: {
               operatingsystem: { type: :entity, resource: 'operatingsystems', namevar: true, desc: 'Title of the operating system.' },
               template_kind: {
                 type: :entity, resource: 'template_kinds', namevar: true, puppet: enum(TEMPLATE_KINDS),
                 desc: 'Template kind, e.g. `provision` or `PXELinux`.',
               },
               provisioning_template: { type: :entity, resource: 'provisioning_templates', desc: 'The default template.' },
             })

      define(:foremanapi_architecture,
             resource: 'architectures',
             precedence: 1,
             summary: 'Manages an architecture.',
             example: <<~EX,
               foremanapi_architecture { 'aarch64':
                 operatingsystems => ['Debian 13'],
               }
             EX
             attributes: { operatingsystems: OPERATINGSYSTEMS })

      define(:foremanapi_medium,
             resource: 'media',
             precedence: 1,
             summary: 'Manages an installation medium.',
             example: <<~EX,
               foremanapi_medium { 'Debian mirror':
                 path             => 'http://deb.debian.org/debian',
                 os_family        => 'Debian',
                 operatingsystems => ['Debian 13'],
                 organizations    => ['Example Org'],
                 locations        => ['Europe/Berlin'],
               }
             EX
             attributes: {
               path: { desc: 'URL of the medium, may contain `$version`, `$major`, `$minor` and `$arch`. Required when creating.' },
               os_family: { puppet: "Optional[#{enum(OS_FAMILIES)}]", desc: 'Operating system family.' },
               operatingsystems: OPERATINGSYSTEMS,
               **TAXONOMIES,
             })

      define(:foremanapi_ptable,
             resource: 'ptables',
             precedence: 1,
             summary: 'Manages a partition table template.',
             desc: 'Locked templates are unlocked for an update and locked again.',
             example: <<~EX,
               foremanapi_ptable { 'Debian LVM':
                 layout           => file('profile/foreman/debian_lvm.erb'),
                 os_family        => 'Debian',
                 operatingsystems => ['Debian 13'],
                 organizations    => ['Example Org'],
               }
             EX
             attributes: {
               layout: { type: :text, desc: 'The template. Required when creating.' },
               os_family: { puppet: "Optional[#{enum(OS_FAMILIES)}]", desc: 'Operating system family.' },
               description: { desc: 'Description of the template.' },
               locked: { type: :boolean, desc: 'Whether the template is locked against changes in the UI.' },
               snippet: { type: :boolean, desc: 'Whether the template is a snippet.' },
               operatingsystems: OPERATINGSYSTEMS,
               audit_comment: { write_only: true, puppet: 'Optional[String]', desc: 'Comment for the audit log of a change.' },
               **TAXONOMIES,
             })

      define(:foremanapi_provisioning_template,
             resource: 'provisioning_templates',
             precedence: 1,
             summary: 'Manages a provisioning template.',
             desc: 'If neither `template_kind` nor `snippet` is set, the kind is taken from the metadata header of the ' \
                   'template when it is created (`<%# kind: ... %>`, `snippet` for a snippet). Locked templates are ' \
                   'unlocked for an update and locked again.',
             example: <<~EX,
               foremanapi_provisioning_template { 'Preseed custom finish':
                 template_kind    => 'finish',
                 template         => file('profile/foreman/preseed_finish.erb'),
                 operatingsystems => ['Debian 13'],
                 organizations    => ['Example Org'],
               }
             EX
             attributes: {
               template_kind: {
                 type: :entity, resource: 'template_kinds',
                 puppet: "Optional[#{enum(TEMPLATE_KINDS)}]",
                 desc: 'Template kind. Snippets have none.',
               },
               snippet: { type: :boolean, desc: 'Whether the template is a snippet.' },
               template: { type: :text, desc: 'The template. Required when creating.' },
               description: { desc: 'Description of the template.' },
               locked: { type: :boolean, desc: 'Whether the template is locked against changes in the UI.' },
               operatingsystems: OPERATINGSYSTEMS,
               audit_comment: { write_only: true, puppet: 'Optional[String]', desc: 'Comment for the audit log of a change.' },
               **TAXONOMIES,
             })
    end
  end
end
