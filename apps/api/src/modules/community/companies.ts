import type { EventCompany } from '@prisma/client';

/** A company at an event. Companies are organizer content (not people): logos are ordinary public images. */
export interface CompanyDto {
  id: string;
  name: string;
  nameMy: string | null;
  logoKey: string | null;
  logoUrl: string | null;
  description: string | null;
  descriptionMy: string | null;
  website: string | null;
  label: string | null;
  labelMy: string | null;
  groupIds: string[];
}

export const COMPANY_ORDER = [{ sortOrder: 'asc' as const }, { id: 'asc' as const }];

export function toCompanyDto(c: EventCompany, url: (key: string | null) => string | null): CompanyDto {
  return {
    id: c.id,
    name: c.name,
    nameMy: c.nameMy,
    logoKey: c.logoKey,
    logoUrl: url(c.logoKey),
    description: c.description,
    descriptionMy: c.descriptionMy,
    website: c.website,
    label: c.label,
    labelMy: c.labelMy,
    groupIds: c.groupIds,
  };
}
