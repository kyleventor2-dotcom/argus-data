"""Pad enrichment utilities. This module never guesses operators or lease ownership."""
from common import rest_get

def list_unenriched_pads(limit=200):
    return rest_get("pads",{"select":"pad_id,spatial_key,lat,lon,operator,lease_name,lease_number,api_numbers,notes","limit":str(limit),"order":"created_at.desc"})

def normalize_pad_record(row):
    required=(row.get("lat"),row.get("lon"))
    if None in required: return {**row,"enrichment_status":"missing_coordinates"}
    return {**row,"enrichment_status":"coordinates_present","operator_verified":bool(row.get("operator")),"lease_verified":bool(row.get("lease_name") or row.get("lease_number"))}

if __name__=="__main__":
    for item in list_unenriched_pads(): print(normalize_pad_record(item))
