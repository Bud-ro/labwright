with Lw.Rows;  use Lw.Rows;
with Lw.Rules; use Lw.Rules;

package Lw.Exports with
  Always_Terminates
is

   Last : constant := Index'Last;

   subtype All_Bytes is Bytes (0 .. Last);
   subtype All_Words is Words (0 .. Last);
   subtype All_Keys is Keys (0 .. Last);
   subtype All_Sections is Section_Table (0 .. Last);
   subtype All_Opaques is Opaque_Table (0 .. Last);
   subtype All_Deviations is Deviation_Table (0 .. Last);
   subtype All_Heaps is Heap_Table (0 .. Last);
   subtype All_Records is Record_Table (0 .. Last);
   subtype All_Items is Item_Table (0 .. Last);
   subtype All_Extents is Extent_Table (0 .. Last);

   function Counted (Count : U64) return Boolean is (Count <= U32_Last);

   function Last_Of (Count : U64) return Big is (Big (Count) - 1) with
     Pre => Counted (Count);

   procedure Png (File : All_Bytes; File_Len : U64; Found : out U32; Start : out U64; Len : out U64) with
     Export, Convention => C, External_Name => "lw_spark_png";

   procedure Measure (Image : All_Bytes; Image_Len : U64; Section_Count : out U64; State : out U32) with
     Export, Convention => C, External_Name => "lw_spark_measure";

   procedure Container
     (Image           : All_Bytes;
      Image_Len       : U64;
      Wrap            : U32;
      File            : out Rows.File_Row;
      Sections        : in out All_Sections;
      Section_Count   : U64;
      Stored_At       : in out All_Words;
      Stored_Len      : in out All_Words;
      Sec_Rel         : in out All_Words;
      Name_At         : in out All_Words;
      Order           : in out All_Words;
      Key             : in out All_Keys;
      Deviations      : in out All_Deviations;
      Deviation_Cap   : U64;
      Deviation_Count : in out U64;
      Pool            : in out All_Bytes;
      Pool_Cap        : U64;
      Pool_Len        : in out U64;
      State           : out U32)
   with Export, Convention => C, External_Name => "lw_spark_container";

   procedure Declared (Payload : All_Bytes; Payload_Len : U64; Is_Envelope : out U32; Len : out U64) with
     Export, Convention => C, External_Name => "lw_spark_declared";

   procedure Magic (Content : All_Bytes; Content_Len : U64; Has : out U32) with
     Export, Convention => C, External_Name => "lw_spark_magic";

   procedure Frame
     (Content         : All_Bytes;
      Content_Len     : U64;
      Section         : U32;
      Heap_Index      : U32;
      Records         : in out All_Records;
      Record_Cap      : U64;
      Record_Count    : in out U64;
      Items           : in out All_Items;
      Item_Cap        : U64;
      Item_Count      : in out U64;
      Pool            : in out All_Bytes;
      Pool_Cap        : U64;
      Pool_Len        : in out U64;
      Deviations      : in out All_Deviations;
      Deviation_Cap   : U64;
      Deviation_Count : in out U64;
      Scopes          : in out All_Words;
      Scope_Cap       : U64;
      Heap            : out Heap_Row;
      Fault           : out Fault_Row;
      Faulted         : out U32;
      State           : out U32)
   with Export, Convention => C, External_Name => "lw_spark_frame";

   procedure Emit
     (File            : Rows.File_Row;
      Sections        : All_Sections;
      Section_Count   : U64;
      Deviations      : All_Deviations;
      Deviation_Count : U64;
      Heaps           : All_Heaps;
      Heap_Count      : U64;
      Records         : All_Records;
      Record_Count    : U64;
      Items           : All_Items;
      Item_Count      : U64;
      Opaques         : All_Opaques;
      Opaque_Count    : U64;
      Pool            : All_Bytes;
      Pool_Len        : U64;
      Ext             : All_Bytes;
      Ext_Len         : U64;
      Ext_At          : All_Words;
      Ext_Size        : All_Words;
      Order           : in out All_Words;
      By_Name         : in out All_Words;
      Names           : in out All_Words;
      Sec_Rels        : in out All_Words;
      Gap_Dev         : in out All_Words;
      Word8_Dev       : in out All_Words;
      Word16_Dev      : in out All_Words;
      Payloads        : in out All_Words;
      Heap_Dev        : in out All_Words;
      Scopes          : in out All_Words;
      Scope_Cap       : U64;
      Target          : in out All_Bytes;
      Target_Cap      : U64;
      Total           : out U64;
      State           : out U32)
   with Export, Convention => C, External_Name => "lw_spark_emit";

   procedure Extents
     (Sections        : All_Sections;
      Section_Count   : U64;
      Deviations      : All_Deviations;
      Deviation_Count : U64;
      Heaps           : All_Heaps;
      Heap_Count      : U64;
      Records         : All_Records;
      Record_Count    : U64;
      Items           : All_Items;
      Item_Count      : U64;
      Opaques         : All_Opaques;
      Opaque_Count    : U64;
      Ext_Size        : All_Words;
      Order           : in out All_Words;
      By_Name         : in out All_Words;
      Names           : in out All_Words;
      Gap_Dev         : in out All_Words;
      Word8_Dev       : in out All_Words;
      Word16_Dev      : in out All_Words;
      Payloads        : in out All_Words;
      Heap_Dev        : in out All_Words;
      Scopes          : in out All_Words;
      Scope_Cap       : U64;
      Marks           : in out All_Extents;
      Mark_Cap        : U64;
      Mark_Count      : out U64;
      State           : out U32)
   with Export, Convention => C, External_Name => "lw_spark_extents";

   procedure Heap_Body
     (Heap_Index      : U64;
      Heaps           : All_Heaps;
      Heap_Count      : U64;
      Records         : All_Records;
      Record_Count    : U64;
      Items           : All_Items;
      Item_Count      : U64;
      Deviations      : All_Deviations;
      Deviation_Count : U64;
      Pool            : All_Bytes;
      Pool_Len        : U64;
      Scopes          : in out All_Words;
      Scope_Cap       : U64;
      Target          : in out All_Bytes;
      Target_Cap      : U64;
      Total           : out U64;
      State           : out U32)
   with Export, Convention => C, External_Name => "lw_spark_heap_body";

   procedure Validate
     (File_Count      : U64;
      Inner_Count     : U64;
      Sections        : All_Sections;
      Section_Count   : U64;
      Opaques         : All_Opaques;
      Opaque_Count    : U64;
      Deviations      : All_Deviations;
      Deviation_Count : U64;
      Heaps           : All_Heaps;
      Heap_Count      : U64;
      Records         : All_Records;
      Record_Count    : U64;
      Items           : All_Items;
      Item_Count      : U64;
      Type_Count      : U64;
      Link_List_Count : U64;
      Pool_Len        : U64;
      Order           : in out All_Words;
      Key             : in out All_Keys;
      Tag_Dup         : in out All_Bytes;
      Data_Seen       : in out All_Bytes;
      Name_Seen       : in out All_Bytes;
      Heap_Owned      : in out All_Bytes;
      Opaque_Owned    : in out All_Bytes;
      Dev_Dup         : in out All_Bytes;
      Stack           : in out All_Words;
      Refused         : out U32;
      Why             : out Refusal)
   with Export, Convention => C, External_Name => "lw_spark_validate";

end Lw.Exports;
