with Law_Kit; use Law_Kit;

package Stored_Laws is

   function All_Laws return Law_List_Ref;

   Zig_Only : constant String :=
     "uncatalogued_records uncatalogued_record_ids heap_type_indices_in_run signal_kinds_u16 signal_kind_bits_clear const_values_on_constants " &
     "colour_records_rgb type_codes_catalogued refnum_kinds_catalogued save_stage_named version_stages libn_clean " &
     "vins_directory link_lists_walked link_kinds_catalogued opaque_by_tag classes_catalogued catalogued_classes_occur " &
     "object_roles_follow_catalogue object_tree_nests object_ids_unique object_bounds_sane object_colors_rgb " &
     "object_colours objects_by_heap references_resolve bounded_objects_drawn summary_names_roots labels_owned " &
     "object_texts_contiguous node_terminals_owned wire_ends_owned wire_segments_placed wire_fidelities " &
     "wire_end_placements wire_type_codes wire_depth_in_range structure_frames_owned top_frames_are_diagrams " &
     "case_frames_reachable case_range_counts_stated node_kinds_link node_kinds structure_kinds terminal_roles " &
     "constant_kinds constant_booleans_binary constant_elements_owned constant_raw_is_value constant_timestamps_dated constant_path_parts draw_rows_grouped draw_rows_say_what " &
     "link_paths_name_links link_names_name_links captions_label selector_strips_on_structures basic_snippet_routes controls_on_panels pane_slots_bound pane_slot_types_agree " &
     "pane_slot_labels_agree selector_labels_match derived_enum_fields_named coverage_per_section undecoded_by_tag " &
     "bytes_by_tag derived_runs_ascend text_encoding_by_basis text_encoding_uncontested utf8_text_one_per_span utf8_text_valid " &
     "utf8_text_by_encoding link_names_clean link_paths_clean plot_names_text xnodes_drawn_from_images type_code_families constant_bodies_beside_labels " &
     "type_views_resolve type_view_rows_in_pool error_clusters_flagged typed_path_constants";

   Pins_Sections_By_Tag : constant String :=
     "ADir=34;BDEx=6606;BDHP=1;BDHb=10067;BDHc=79;BDPW=9211;BDSE=10146;BDTS=34;BFAL=3223" &
     ";BKMK=954;BNID=3047;CCSG=139;CCST=4836;CNST=1274;CONP=10514;COUT=21;CPC2=10064;CPD2=66" &
     ";CPMp=4571;CPSP=66;CPST=220;CPTM=1;DFDS=5531;DLDR=4571;DLLP=1;DSIM=19003;DSTM=1;DTHP=10147" &
     ";FLAG=46;FPEx=6606;FPHP=1;FPHb=10067;FPHc=79;FPRT=19;FPSE=10146;FPTD=4571;FPTS=34" &
     ";FTAB=10147;GCDI=1511;GCPR=4971;GTMI=48;HBIN=22;HBUF=22;HIST=10147;HLPP=312;HLPT=439" &
     ";HLPU=100;HLPW=98;HLPX=159;ICON=9908;IPSR=208;LIBN=6675;LIbd=10147;LIds=5531;LIfp=10147" &
     ";LIvi=10147;LPIN=921;LPTH=46;LST#=1;LVSR=10147;MNGI=3561;MUID=10146;NUID=3527;OBSG=297" &
     ";OMId=6;PALM=54;PATH=17;PICC=4951;PLM2=114;PRT =4122;RSID=1;RTMP=3;RTSG=10146;SCSR=3667" &
     ";STR =538;STR#=71;STRG=3655;SUID=3047;TITL=1263;TM80=10818;TRec=6338;UCRF=403;VCTP=10083" &
     ";VICD=10341;VIMS=42;VIMV=9;VINS=938;VITS=9240;VPDP=8569;WEMF=11;icl4=6026;icl8=10627" &
     ";vers=32029";
   Pins_Compressed_By_Tag : constant String :=
     "BDHb=10067;BDHc=79;DFDS=5530;FPHb=10067;FPHc=79;GCDI=1511;TM80=10511;VCTP=10083;VICD=10340";
   Pins_Deviations_By_Rule : constant String :=
     "reserved_words=28;descriptor_word16=1876;type_length=37535";
   Pins_Faults_By_Reason : constant String :=
     "heap_unknown_lead=39;heap_close_mismatch=2";
   Pins_Records_By_Shape : constant String :=
     "record_object=6136822;record_list=6298829;record_number=24623315;record_bytes=4590290" &
     ";record_reference=3120464;record_token=49";
   Pins_Record_Forms : constant String :=
     "form_long_length=6;form_wide_oid=4;form_unclosed=306;form_opcode=3169160" &
     ";form_flag_set=25756;form_short_list=2542265";
   Pins_Items_By_Kind : constant String :=
     "item_number=6298829;item_number_fa=19368";
   Pins_Type_Shapes : constant String :=
     "type_empty=91306;type_numeric=125999;type_enum=17411;type_string=80849;type_array=41561" &
     ";type_cluster=159226;type_function=48098;type_measure=1911;type_refnum=61830" &
     ";type_pointer=1669;type_typedef=37535;type_poly=1164;type_tag=610;type_other=68977";
   Pins_Labelled_Types : constant String :=
     "type_empty=69869;type_numeric=87401;type_enum=14180;type_string=74502;type_array=28396" &
     ";type_cluster=71429;type_measure=1747;type_refnum=50218;type_pointer=1;type_tag=323" &
     ";type_other=692";
   Pins_Empty_Compound_Types : constant String :=
     "type_cluster=280";
   Pins_Rows_By_Table : constant String :=
     "file=10217;section=392511;opaque=340363;deviation=39439;word=3771421;text=285092" &
     ";heap=20134;record=44769769;item=6318197;type_pool=10209;type=738146;type_map=10818" &
     ";type_map_entry=567037;heap_types=10147;data_space=0;data_slot=0;link_list=0;link=0" &
     ";link_part=0;text_block=0;number_block=0;digest=0;version=0;save_record=0;history=0" &
     ";font_table=0;font=0;type_ref=0;icon=0;image=0;picture=0;picture_chunk=0;code=0" &
     ";tag_store=0;tag_entry=0;print=0;metafile=0;metafile_record=0;text_record=0;fault=41" &
     ";object=0;reference=0;node=0;terminal=0;wire=0;wire_end=0;wire_segment=0;structure=0" &
     ";frame=0;case_range=0;constant=0;control=0;draw=0;derived_word=0;derived_text=0" &
     ";link_path=0;pane_slot=0;summary=0;utf8_text=0;coverage=0;object_text=0;label=0;text_run=0";
   Pins_Catalogue_Rows : constant String :=
     "tag=0;class=0;attribute=0;type_code=0;link_kind=0;refnum_kind=0;measure_flavour=0" &
     ";primitive=0;primitive_terminal=0;rule=26;enum=403";

end Stored_Laws;
