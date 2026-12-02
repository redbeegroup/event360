'use client';

import { usePathname, useRouter, useSearchParams } from 'next/navigation';

/** Guest list filter: reloads the page with `?group=<id>` (a group id is not personal data) and keeps the other query parameters, such as `?guest=`. */
export function GroupFilter({
  selected,
  label,
  allLabel,
  groups,
}: {
  selected: string;
  label: string;
  allLabel: string;
  groups: { value: string; label: string }[];
}) {
  const router = useRouter();
  const pathname = usePathname();
  const params = useSearchParams();
  return (
    <div className="field" style={{ maxWidth: 320 }}>
      <label htmlFor="guest-group-filter">{label}</label>
      <select
        id="guest-group-filter"
        value={selected}
        onChange={(e) => {
          const next = new URLSearchParams(params.toString());
          if (e.target.value) next.set('group', e.target.value);
          else next.delete('group');
          router.replace(`${pathname}${next.size ? `?${next}` : ''}`, { scroll: false });
        }}
      >
        <option value="">{allLabel}</option>
        {groups.map((g) => <option key={g.value} value={g.value}>{g.label}</option>)}
      </select>
    </div>
  );
}
