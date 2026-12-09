with Law_Kit; use Law_Kit;

package Stored_Laws is

   function All_Laws return Law_List_Ref;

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
     "reserved_words=28;descriptor_word16=1876;type_length=38846";
   Pins_Faults_By_Reason : constant String :=
     "link_undecoded=3;data_space_no_context=1;declared_undecoded=25";
   Pins_Records_By_Shape : constant String :=
     "record_object=6182412;record_list=6343764;record_number=24811475;record_bytes=4604935" &
     ";record_reference=3144690";
   Pins_Record_Forms : constant String :=
     "form_wide_oid=4;form_opcode=3178964;form_flag_set=25856;form_short_list=2561400;form_bare_oid=36303" &
     ";form_void_oid=8852";
   Pins_Counted_Length_Widths : constant String :=
     "0x10019=15634;0x10020=2;0x10022=923;0x1002e=2098;0x100fa=23;0x10117=4;0x1017c=12;0x1025a=168" &
     ";0x1025d=51;0x1026c=436;0x2001f=4;0x2025a=15;0x2026c=40";
   Pins_Items_By_Kind : constant String :=
     "item_number=6343764;item_number_fa=19386";
   Pins_Type_Shapes : constant String :=
     "type_empty=100962;type_numeric=129362;type_enum=17676;type_string=98232;type_array=44060" &
     ";type_cluster=161913;type_function=48818;type_measure=1930;type_refnum=62845" &
     ";type_pointer=1669;type_typedef=38846;type_poly=1164;type_tag=616;type_other=65;type_block=6100" &
     ";type_block_of=57869;type_holder=4769;type_map=141;type_unit=33";
   Pins_Labelled_Types : constant String :=
     "type_empty=72224;type_numeric=89902;type_enum=14441;type_string=81516;type_array=29385" &
     ";type_cluster=73922;type_measure=1761;type_refnum=51140;type_pointer=1;type_tag=329" &
     ";type_other=22;type_block=114;type_block_of=379;type_holder=23;type_map=128;type_unit=26";
   Pins_Empty_Compound_Types : constant String :=
     "type_cluster=281";
   Pins_Rows_By_Table : constant String :=
     "file=10217;section=392511;opaque=199;deviation=40750;word=5628280;text=489184;heap=20134" &
     ";record=45087276;item=6363150;type_pool=34548;type=777070;type_map=10818;type_map_entry=567037" &
     ";heap_types=10147;data_space=5530;data_slot=64432;link_list=35969;link=107371;link_part=1176639" &
     ";text_block=19072;number_block=88552;number_record=432175;digest=23460;version=32029" &
     ";save_record=10147;history=10147;font_table=10147;font=52011;type_ref=25215;icon=26561;image=19003" &
     ";picture=19903;picture_chunk=55201;code=10341;code_region=31659;code_import=91517;code_fixup=535115" &
     ";tag_store=9308;tag_entry=22141;variant=23440;icon_edit=4540;icon_layer=12645;print=4122;metafile=11" &
     ";metafile_record=228;text_record=6338;c_heap=158;directory=34;directory_entry=403;fault=29;object=6153726;reference=3128221;node=295515;terminal=1659376;wire=481261" &
     ";wire_end=1013886;wire_segment=943016;structure=29015;frame=69413;case_range=41797;constant=465764" &
     ";control=51506;draw=1306706;derived_word=8813;derived_text=586312;link_name=107371;link_path=146479" &
     ";type_view=777070;type_member=1552458;pane_slot=121925;summary=10217;utf8_text=4345;coverage=392511" &
     ";object_text=457513;label=526525;text_run=168365";
   Pins_Catalogue_Rows : constant String :=
     "tag=117;class=246;attribute=174;type_code=58;link_kind=52;refnum_kind=29;measure_flavour=19" &
     ";primitive=228;primitive_terminal=1717;rule=27;enum=440";
   Pins_Held_Type_Codes : constant String :=
     "0x6270=4413;0x6300=1808;0x6302=541;0x6303=5353;0x6304=27;0x6305=108;0x6306=87;0x6307=1035;0x6308=48" &
     ";0x6309=35;0x630a=2209;0x630b=16;0x630d=12;0x6315=1;0x6316=152;0x6317=20;0x631a=17;0x6321=2882" &
     ";0x6330=3571;0x6332=945;0x6333=121;0x6337=492;0x6340=555;0x6350=435;0x6353=466;0x6354=97;0x6360=7" &
     ";0x6363=3;0x6364=21;0x6370=1769;0x6374=1;0x6380=17;0x63f0=1597;0x63f1=3453;0x63f2=239;0x6403=14765" &
     ";0x6405=6215;0x6450=7290;0x6463=835;0x6480=596;0x6483=28;0x6580=331;0x7303=3;0x7308=1;0x7330=8" &
     ";0x7332=11;0x7370=2";
   Pins_Function_Patterns : constant String :=
     "0x1=914;0x80002=525;0x100003=151;0x120003=70;0x180003=6;0x190003=199;0x200004=117;0x220004=1" &
     ";0x280004=461;0x300004=3;0x310004=441;0x380005=20;0x3a0005=29;0x400005=12;0x420005=18;0x480006=5" &
     ";0x500006=422;0x510006=1;0x580007=113;0x5a0007=6;0x5b0007=45;0x600008=940;0x610008=24;0x680009=48" &
     ";0x6e0009=1;0x70000a=70;0x78000c=29534;0x800006=2;0x820006=3;0x880007=3;0x8a0007=3;0x900008=3;0x980009=9" &
     ";0x9a0009=2;0xa0000a=463;0xa1000a=168;0xa8000b=66;0xb00009=69;0xb30009=3;0xc00007=32;0xc80008=14" &
     ";0xd0000a=712;0xe00008=3;0xe20008=1;0xe8000b=308;0xea000b=87;0xf00004=3;0xf80005=18;0xf90005=53" &
     ";0x1000006=3;0x1020006=8;0x1080010=3496;0x1100014=8693;0x118001c=417";
   Pins_Refnum_Tails : constant String :=
     "0x0=35;0x100=5723;0x200=189;0x400=1173;0x500=108;0x701=140;0x801=22179;0x802=15;0x900=163;0xe01=241" &
     ";0xf01=200;0x1000=5;0x1100=604;0x1200=1687;0x1401=67;0x1501=443;0x1701=1141;0x1801=175;0x1900=5094" &
     ";0x1902=2;0x1b02=10;0x1d01=212;0x1e00=10094;0x1e01=10174;0x1e02=3;0x2000=14;0x2001=2698;0x2100=61" &
     ";0x2200=153;0x2300=24;0x2500=3;0x2600=1;0x2702=14";
   Pins_Type_Index_Counts : constant String :=
     "0x1a01=13;0x1a02=1;0x1a03=3;0x1a04=15;0x1b02=1;0x7402=141";

end Stored_Laws;
