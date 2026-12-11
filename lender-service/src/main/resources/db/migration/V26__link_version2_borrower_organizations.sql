ALTER TABLE borrower_connection ADD COLUMN version2_organization_reference VARCHAR(80);
ALTER TABLE borrower_connection ADD COLUMN version2_route_key VARCHAR(121);
CREATE UNIQUE INDEX uq_borrower_connection_version2_route ON borrower_connection (version2_route_key);
