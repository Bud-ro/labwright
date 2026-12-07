with Lw.Rows;  use Lw.Rows;
with Lw.Rules; use Lw.Rules;
with Lw.Types; use Lw.Types;
with Lw.Maps;  use Lw.Maps;
with Lw.Typed; use Lw.Typed;
with Lw.Container_Spec;
with Lw.Catalogue_Data;
with Lw.Derived_Calls;
with Lw.Graph_Calls;
with Lw.Diagram_Calls;
with Lw.Text_Calls;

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
   subtype All_Types is Type_Table (0 .. Last);
   subtype All_Word_Rows is Word_Table (0 .. Last);
   subtype All_Text_Rows is Text_Table (0 .. Last);
   subtype All_Pools is Pool_Table (0 .. Last);
   subtype All_Maps is Map_Table (0 .. Last);
   subtype All_Entries is Entry_Table (0 .. Last);
   subtype All_Heap_Types is Heap_Types_Table (0 .. Last);
   subtype All_Faults is Fault_Table (0 .. Last);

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
      Gap             : in out All_Words;
      Word8           : in out All_Words;
      Word16          : in out All_Words;
      By_Name         : in out All_Words;
      Firsts          : in out All_Words;
      Files           : out Container_Spec.File_Devs;
      Shape           : out Container_Spec.Frame;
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
      Type_Rows       : All_Types;
      Type_Count      : U64;
      Word_Rows       : All_Word_Rows;
      Word_Count      : U64;
      Text_Rows       : All_Text_Rows;
      Text_Count      : U64;
      Pools           : All_Pools;
      Pool_Count      : U64;
      Maps            : All_Maps;
      Map_Count       : U64;
      Entries         : All_Entries;
      Entry_Count     : U64;
      Heap_Types      : All_Heap_Types;
      Heap_Types_Count : U64;
      Type_Dev        : in out All_Words;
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
      Firsts          : in out All_Words;
      Scopes          : in out All_Words;
      Scope_Cap       : U64;
      Target          : in out All_Bytes;
      Target_Cap      : U64;
      Files           : out Container_Spec.File_Devs;
      Shape           : out Container_Spec.Frame;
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
      Type_Rows       : All_Types;
      Type_Count      : U64;
      Word_Rows       : All_Word_Rows;
      Word_Count      : U64;
      Text_Rows       : All_Text_Rows;
      Text_Count      : U64;
      Pools           : All_Pools;
      Pool_Count      : U64;
      Maps            : All_Maps;
      Map_Count       : U64;
      Entries         : All_Entries;
      Entry_Count     : U64;
      Heap_Types      : All_Heap_Types;
      Heap_Types_Count : U64;
      Type_Dev        : in out All_Words;
      Pool            : All_Bytes;
      Pool_Len        : U64;
      Ext_Size        : All_Words;
      Order           : in out All_Words;
      By_Name         : in out All_Words;
      Names           : in out All_Words;
      Gap_Dev         : in out All_Words;
      Word8_Dev       : in out All_Words;
      Word16_Dev      : in out All_Words;
      Payloads        : in out All_Words;
      Heap_Dev        : in out All_Words;
      Sec_Rels        : in out All_Words;
      Firsts          : in out All_Words;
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

   procedure Convert
     (Sections         : in out All_Sections;
      Section_Count    : U64;
      Opaques          : in out All_Opaques;
      Opaque_Count     : in out U64;
      Pool             : All_Bytes;
      Pool_Len         : U64;
      Scratch          : in out All_Bytes;
      Echo             : in out All_Bytes;
      Scratch_Cap      : U64;
      Type_Rows        : in out All_Types;
      Type_Cap         : U64;
      Type_Count       : in out U64;
      Word_Rows        : in out All_Word_Rows;
      Word_Cap         : U64;
      Word_Count       : in out U64;
      Text_Rows        : in out All_Text_Rows;
      Text_Cap         : U64;
      Text_Count       : in out U64;
      Deviations       : in out All_Deviations;
      Deviation_Cap    : U64;
      Deviation_Count  : in out U64;
      Pend_Row         : in out All_Words;
      Pend_At          : in out All_Words;
      Pend_End         : in out All_Words;
      Type_Dev         : in out All_Words;
      Pools            : in out All_Pools;
      Pool_Cap         : U64;
      Pool_Count       : in out U64;
      Maps             : in out All_Maps;
      Map_Cap          : U64;
      Map_Count        : in out U64;
      Entries          : in out All_Entries;
      Entry_Cap        : U64;
      Entry_Count      : in out U64;
      Heap_Types       : in out All_Heap_Types;
      Heap_Types_Cap   : U64;
      Heap_Types_Count : in out U64;
      Faults           : in out All_Faults;
      Fault_Cap        : U64;
      Fault_Count      : in out U64;
      Dropped          : in out All_Bytes;
      Renumber         : in out All_Words;
      Store            : in out All_Bytes;
      Store_Len        : U64;
      Where            : in out All_Words;
      File_Kind        : U32;
      Inner            : All_Words;
      Inner_Len        : U64;
      Version          : in out All_Words;
      State            : out U32)
   with Export, Convention => C, External_Name => "lw_spark_convert";

   procedure Room
     (Sections      : All_Sections;
      Section_Count : U64;
      Opaques       : All_Opaques;
      Opaque_Count  : U64;
      Need          : in out All_Words;
      Widest        : out U64)
   with Export, Convention => C, External_Name => "lw_spark_room";

   procedure Declared_Extents
     (Sections         : All_Sections;
      Section_Count    : U64;
      Type_Rows        : All_Types;
      Type_Count       : U64;
      Word_Rows        : All_Word_Rows;
      Word_Count       : U64;
      Text_Rows        : All_Text_Rows;
      Text_Count       : U64;
      Pools            : All_Pools;
      Pool_Count       : U64;
      Type_Dev         : in out All_Words;
      Deviations       : All_Deviations;
      Deviation_Count  : U64;
      Pool             : All_Bytes;
      Pool_Len         : U64;
      Store            : All_Bytes;
      Store_Len        : U64;
      Where            : All_Words;
      Sec_At           : in out All_Words;
      Marks            : in out All_Extents;
      Spare            : in out All_Extents;
      Mark_Cap         : U64;
      Mark_Count       : in out U64;
      State            : out U32)
   with Export, Convention => C, External_Name => "lw_spark_declared_extents";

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
      Pool            : All_Bytes;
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

   procedure Validate_Typed
     (Sections         : All_Sections;
      Section_Count    : U64;
      Deviations       : All_Deviations;
      Deviation_Count  : U64;
      Type_Rows        : All_Types;
      Type_Count       : U64;
      Word_Rows        : All_Word_Rows;
      Word_Count       : U64;
      Text_Rows        : All_Text_Rows;
      Text_Count       : U64;
      Pools            : All_Pools;
      Pool_Count       : U64;
      Maps             : All_Maps;
      Map_Count        : U64;
      Entries          : All_Entries;
      Entry_Count      : U64;
      Heap_Types       : All_Heap_Types;
      Heap_Types_Count : U64;
      Pool             : All_Bytes;
      Pool_Len         : U64;
      Store            : All_Bytes;
      Store_Len        : U64;
      Where            : All_Words;
      Owned            : in out All_Bytes;
      Type_Dev         : in out All_Words;
      Earlier          : U32;
      Earlier_Why      : Refusal;
      Refused          : out U32;
      Why              : out Refusal)
   with Export, Convention => C, External_Name => "lw_spark_validate_typed";

   procedure Typed_Body
     (Section          : Section_Row;
      Type_Rows        : All_Types;
      Type_Count       : U64;
      Word_Rows        : All_Word_Rows;
      Word_Count       : U64;
      Text_Rows        : All_Text_Rows;
      Text_Count       : U64;
      Pools            : All_Pools;
      Pool_Count       : U64;
      Maps             : All_Maps;
      Map_Count        : U64;
      Entries          : All_Entries;
      Entry_Count      : U64;
      Heap_Types       : All_Heap_Types;
      Heap_Types_Count : U64;
      Type_Dev         : in out All_Words;
      Deviations       : All_Deviations;
      Deviation_Count  : U64;
      Pool             : All_Bytes;
      Pool_Len         : U64;
      Store            : All_Bytes;
      Store_Len        : U64;
      Where            : All_Words;
      Target           : in out All_Bytes;
      Target_Cap       : U64;
      Total            : out U64;
      State            : out U32)
   with Export, Convention => C, External_Name => "lw_spark_typed_body";

   procedure Catalogue_Counts (Counts : in out All_Words) with
     Export, Convention => C, External_Name => "lw_spark_catalogue_counts";

   procedure Catalogue
     (Tag                : out Catalogue_Data.Tag_Block;
      Class              : out Catalogue_Data.Class_Block;
      Attribute          : out Catalogue_Data.Attribute_Block;
      Type_Code          : out Catalogue_Data.Type_Code_Block;
      Link_Kind          : out Catalogue_Data.Link_Kind_Block;
      Refnum_Kind        : out Catalogue_Data.Refnum_Kind_Block;
      Measure_Flavour    : out Catalogue_Data.Measure_Flavour_Block;
      Primitive          : out Catalogue_Data.Primitive_Block;
      Primitive_Terminal : out Catalogue_Data.Primitive_Terminal_Block;
      Rule               : out Catalogue_Data.Rule_Block;
      Enum               : out Catalogue_Data.Enum_Block;
      Pool               : in out Catalogue_Data.Pool_Block)
   with Export, Convention => C, External_Name => "lw_spark_catalogue";

   procedure Scratch_Sizes (Sizes : in out All_Words) with
     Export, Convention => C, External_Name => "lw_spark_scratch_sizes";

   procedure Objects
     (Sections         : All_Sections;
      Section_Count    : U64;
      Heaps            : All_Heaps;
      Heap_Count       : U64;
      Records          : All_Records;
      Record_Count     : U64;
      Pool             : All_Bytes;
      Pool_Len         : U64;
      Word_Rows        : All_Word_Rows;
      Word_Count       : U64;
      Type_Rows        : All_Types;
      Type_Count       : U64;
      Pools            : All_Pools;
      Pool_Count       : U64;
      Heap_Types       : All_Heap_Types;
      Heap_Types_Count : U64;
      Object_Rows      : in out Derived_Calls.All_Objects;
      Reference_Rows   : in out Derived_Calls.All_References;
      Work             : in out Derived_Calls.All_Work;
      Scopes           : in out Derived_Calls.All_Scopes;
      Key              : in out All_Keys;
      Order            : in out All_Words;
      Cap              : U64;
      Object_Count     : out U64;
      Reference_Count  : out U64;
      State            : out U32)
   with Export, Convention => C, External_Name => "lw_spark_objects";

   procedure Text_Bound (Records : All_Records; Record_Count : U64; Bound : out U64) with
     Export, Convention => C, External_Name => "lw_spark_text_bound";

   procedure Texts
     (Sections          : All_Sections;
      Section_Count     : U64;
      Heaps             : All_Heaps;
      Heap_Count        : U64;
      Records           : All_Records;
      Record_Count      : U64;
      Pool              : All_Bytes;
      Pool_Len          : U64;
      Object_Rows       : Derived_Calls.All_Objects;
      Object_Count      : U64;
      Font_Tables       : Derived_Calls.All_Font_Tables;
      Font_Table_Count  : U64;
      Fonts             : Derived_Calls.All_Fonts;
      Font_Count        : U64;
      Work              : in out Derived_Calls.All_Text_Work;
      Found             : in out Derived_Calls.All_Found;
      Key               : in out All_Keys;
      Order             : in out All_Words;
      Found_Cap         : U64;
      Runs              : in out Derived_Calls.All_Runs;
      Scopes            : in out Derived_Calls.All_Text_Scopes;
      Run_Cap           : U64;
      Texts_Out         : in out Derived_Calls.All_Object_Texts;
      Labels_Out        : in out Derived_Calls.All_Labels;
      Runs_Out          : in out Derived_Calls.All_Text_Runs;
      Text_Count        : out U64;
      Label_Count       : out U64;
      Run_Count         : out U64;
      State             : out U32)
   with Export, Convention => C, External_Name => "lw_spark_texts";

   procedure View_Bound
     (Type_Rows : All_Types; Type_Count : U64; Word_Rows : All_Word_Rows; Word_Count : U64; Bound : out U64)
   with Export, Convention => C, External_Name => "lw_spark_view_bound";

   procedure Type_Views
     (Type_Rows    : All_Types;
      Type_Count   : U64;
      Word_Rows    : All_Word_Rows;
      Word_Count   : U64;
      Pools        : All_Pools;
      Pool_Count   : U64;
      Views        : in out Derived_Calls.All_Views;
      Members      : in out Derived_Calls.All_Members;
      Member_Cap   : U64;
      Member_Count : out U64;
      State        : out U32)
   with Export, Convention => C, External_Name => "lw_spark_type_views";

   procedure Link_Bound
     (Links      : Derived_Calls.All_Links;
      Link_Count : U64;
      Parts      : Derived_Calls.All_Link_Parts;
      Part_Count : U64;
      Paths      : out U64;
      Components : out U64)
   with Export, Convention => C, External_Name => "lw_spark_link_bound";

   procedure Link_Rows
     (Links      : Derived_Calls.All_Links;
      Link_Count : U64;
      Parts      : Derived_Calls.All_Link_Parts;
      Part_Count : U64;
      Pool       : All_Bytes;
      Pool_Len   : U64;
      Names      : in out Derived_Calls.All_Link_Names;
      Paths      : in out Derived_Calls.All_Link_Paths;
      Path_Cap   : U64;
      Texts      : in out All_Text_Rows;
      Text_Cap   : U64;
      Path_Count : out U64;
      Text_Count : out U64;
      State      : out U32)
   with Export, Convention => C, External_Name => "lw_spark_links";

   procedure Library_Bound
     (Sections      : All_Sections;
      Section_Count : U64;
      Blocks        : Derived_Calls.All_Blocks;
      Block_Count   : U64;
      Bound         : out U64)
   with Export, Convention => C, External_Name => "lw_spark_library_bound";

   procedure Summary
     (Sections         : All_Sections;
      Section_Count    : U64;
      Heaps            : All_Heaps;
      Heap_Count       : U64;
      Records          : All_Records;
      Record_Count     : U64;
      Pool             : All_Bytes;
      Pool_Len         : U64;
      Text_Rows        : All_Text_Rows;
      Text_Count       : U64;
      Type_Rows        : All_Types;
      Type_Count       : U64;
      Versions         : Derived_Calls.All_Versions;
      Version_Count    : U64;
      Font_Tables      : Derived_Calls.All_Font_Tables;
      Font_Table_Count : U64;
      Fonts            : Derived_Calls.All_Fonts;
      Font_Count       : U64;
      Blocks           : Derived_Calls.All_Blocks;
      Block_Count      : U64;
      Link_Lists       : Derived_Calls.All_Link_Lists;
      Link_List_Count  : U64;
      Object_Rows      : Derived_Calls.All_Objects;
      Object_Count     : U64;
      Link_Texts       : All_Text_Rows;
      Link_Text_Count  : U64;
      Summary_Out      : out Derived_Calls.One_Summary;
      Texts_Out        : in out All_Text_Rows;
      Text_Cap         : U64;
      Text_Made        : out U64;
      State            : out U32)
   with Export, Convention => C, External_Name => "lw_spark_summary";

   procedure Graph_Scratch_Sizes (Sizes : in out All_Words) with
     Export, Convention => C, External_Name => "lw_spark_graph_scratch_sizes";

   procedure Structures
     (Counts     : Graph_Calls.Count_Slots;
      Sections   : All_Sections;
      Heaps      : All_Heaps;
      Records    : All_Records;
      Pool       : All_Bytes;
      Objects    : Derived_Calls.All_Objects;
      References : Derived_Calls.All_References;
      Facts      : in out Graph_Calls.All_Facts;
      Ref_Rows   : in out All_Words;
      Scopes     : in out Graph_Calls.All_Graph_Scopes;
      Key        : in out All_Keys;
      Order      : in out All_Words;
      Frame_List : in out All_Words;
      Sel        : in out Graph_Calls.All_Selectors;
      Strings    : in out Graph_Calls.All_Pool_Strings;
      Frame_Of   : in out All_Words;
      Structs    : in out Graph_Calls.All_Structures;
      Frames     : in out Graph_Calls.All_Frames;
      Ranges     : in out Graph_Calls.All_Ranges;
      Made       : in out Graph_Calls.Count_Slots;
      State      : out U32)
   with Export, Convention => C, External_Name => "lw_spark_structures";

   procedure Constants
     (Counts     : Graph_Calls.Count_Slots;
      Caps       : Graph_Calls.Count_Slots;
      Sections   : All_Sections;
      Heaps      : All_Heaps;
      Records    : All_Records;
      Pool       : All_Bytes;
      Objects    : Derived_Calls.All_Objects;
      References : Derived_Calls.All_References;
      Type_Rows  : All_Types;
      Word_Rows  : All_Word_Rows;
      Pools      : All_Pools;
      Facts      : in out Graph_Calls.All_Facts;
      Ref_Rows   : in out All_Words;
      Scopes     : in out Graph_Calls.All_Graph_Scopes;
      Key        : in out All_Keys;
      Order      : in out All_Words;
      Controls   : in out Graph_Calls.All_Controls;
      Items      : in out All_Text_Rows;
      Typed      : in out All_Words;
      Elements   : in out Graph_Calls.All_Constants;
      Dims       : in out All_Word_Rows;
      Parts      : in out All_Text_Rows;
      Rows       : in out Graph_Calls.All_Constants;
      Dims_Out   : in out All_Word_Rows;
      Parts_Out  : in out All_Text_Rows;
      Prefix     : All_Text_Rows;
      Texts_Out  : in out All_Text_Rows;
      Paths_Of   : in out Graph_Calls.All_Node_Paths;
      Made       : in out Graph_Calls.Count_Slots;
      State      : out U32)
   with Export, Convention => C, External_Name => "lw_spark_constants";

   procedure Diagram_Scratch_Sizes (Sizes : in out All_Words) with
     Export, Convention => C, External_Name => "lw_spark_diagram_scratch_sizes";

   procedure First_Constant_Caps (Derived_Texts : U64; Caps : out Graph_Calls.Count_Slots) with
     Export, Convention => C, External_Name => "lw_spark_constant_first_caps";

   procedure Grow_Constant_Caps (Derived_Texts : U64; Caps : in out Graph_Calls.Count_Slots; Ok : out U32) with
     Export, Convention => C, External_Name => "lw_spark_constant_grow_caps";

   procedure First_Graph_Caps (Objects : U64; Cap : out Diagram_Calls.Caps) with
     Export, Convention => C, External_Name => "lw_spark_graph_first_caps";

   procedure Grow_Graph_Caps (Cap : in out Diagram_Calls.Caps; Ok : out U32) with
     Export, Convention => C, External_Name => "lw_spark_graph_grow_caps";

   procedure Graph
     (Counts     : Graph_Calls.Count_Slots;
      Cap        : Diagram_Calls.Caps;
      Sections   : All_Sections;
      Heaps      : All_Heaps;
      Records    : All_Records;
      Pool       : All_Bytes;
      Objects    : Derived_Calls.All_Objects;
      References : Derived_Calls.All_References;
      Type_Rows  : All_Types;
      Word_Rows  : All_Word_Rows;
      Pools      : All_Pools;
      Versions   : Derived_Calls.All_Versions;
      Images     : Diagram_Calls.All_Images;
      Link_Lists : Derived_Calls.All_Link_Lists;
      Links      : Derived_Calls.All_Links;
      Link_Parts : Derived_Calls.All_Link_Parts;
      Texts      : All_Text_Rows;
      Type_Refs  : Diagram_Calls.All_Type_Refs;
      Blocks     : Diagram_Calls.All_Number_Blocks;
      Structs    : Graph_Calls.All_Structures;
      Frames     : Graph_Calls.All_Frames;
      Paths_Of   : Graph_Calls.All_Node_Paths;
      Facts      : in out Graph_Calls.All_Facts;
      Ref_Rows   : in out All_Words;
      Scopes     : in out Graph_Calls.All_Graph_Scopes;
      Key        : in out All_Keys;
      Order      : in out All_Words;
      Attach_Of  : in out All_Words;
      Dco_Of     : in out All_Words;
      Slots      : in out Diagram_Calls.All_Slots;
      List_A     : in out All_Words;
      List_B     : in out All_Words;
      Pend       : in out Diagram_Calls.All_Pending;
      Pairs      : in out Diagram_Calls.All_Pairs;
      Node_Rows  : in out Diagram_Calls.All_Nodes;
      Terms      : in out Diagram_Calls.All_Terminals;
      Wires      : in out Diagram_Calls.All_Wires;
      Ends       : in out Diagram_Calls.All_Wire_Ends;
      Paths      : in out Diagram_Calls.All_Paths;
      Path_Nodes : in out Diagram_Calls.All_Path_Nodes;
      Wire_Of    : in out All_Words;
      Hidden     : in out Diagram_Calls.All_Flags;
      Sums       : in out Diagram_Calls.All_Sums;
      Visible    : in out Diagram_Calls.All_Flags;
      Drawn      : in out Diagram_Calls.All_Flags;
      Parent     : in out All_Words;
      Table      : in out Diagram_Calls.All_Meetings;
      Cover_L    : in out Diagram_Calls.All_Heap_Items;
      Icon_L     : in out Diagram_Calls.All_Heap_Items;
      Furn_L     : in out Diagram_Calls.All_Heap_Items;
      Shell_L    : in out Diagram_Calls.All_Heap_Items;
      Segs       : in out Diagram_Calls.All_Segments;
      Controls   : in out Graph_Calls.All_Controls;
      Items      : in out All_Text_Rows;
      Typed      : in out All_Words;
      Data_Items : in out All_Words;
      Bound      : in out All_Words;
      Pane_Slots : in out Diagram_Calls.All_Pane_Slots;
      Draw_Slots : in out Diagram_Calls.All_Draw_Slots;
      Sort_Key   : in out All_Keys;
      Draws      : in out Diagram_Calls.All_Draws;
      Made       : in out Graph_Calls.Count_Slots;
      State      : out U32)
   with Export, Convention => C, External_Name => "lw_spark_graph";

   procedure Utf8_Spans
     (Spans    : in out Text_Calls.All_Spans;
      Count    : U64;
      Pool     : All_Bytes;
      Pool_Len : U64;
      Keys     : in out All_Keys;
      Order    : in out All_Words;
      Kept     : out U64;
      Bound    : out U64)
   with Export, Convention => C, External_Name => "lw_spark_utf8_spans";

   procedure Utf8_Texts
     (Spans     : Text_Calls.All_Spans;
      Kept      : U64;
      Pool      : All_Bytes;
      Pool_Len  : U64;
      Encoding  : U32;
      Rows      : in out Text_Calls.All_Utf8_Texts;
      Extra     : in out All_Bytes;
      Extra_Cap : U64;
      Extra_Len : out U64;
      State     : out U32)
   with Export, Convention => C, External_Name => "lw_spark_utf8_texts";

   procedure Coverage
     (Sections         : All_Sections;
      Section_Count    : U64;
      Deviations       : All_Deviations;
      Deviation_Count  : U64;
      Heaps            : All_Heaps;
      Heap_Count       : U64;
      Records          : All_Records;
      Record_Count     : U64;
      Items            : All_Items;
      Item_Count       : U64;
      Opaques          : All_Opaques;
      Opaque_Count     : U64;
      Type_Rows        : All_Types;
      Type_Count       : U64;
      Word_Rows        : All_Word_Rows;
      Word_Count       : U64;
      Text_Rows        : All_Text_Rows;
      Text_Count       : U64;
      Pools            : All_Pools;
      Pool_Count       : U64;
      Maps             : All_Maps;
      Map_Count        : U64;
      Entry_Rows       : All_Entries;
      Entry_Count      : U64;
      Heap_Types       : All_Heap_Types;
      Heap_Types_Count : U64;
      Pool             : All_Bytes;
      Pool_Len         : U64;
      Store            : All_Bytes;
      Store_Len        : U64;
      Where            : All_Words;
      Ext_Len          : All_Words;
      Inner            : All_Keys;
      Type_Dev         : in out All_Words;
      Heap_Dev         : in out All_Words;
      Payloads         : in out All_Words;
      Rows             : in out Text_Calls.All_Coverage;
      State            : out U32)
   with Export, Convention => C, External_Name => "lw_spark_coverage";

end Lw.Exports;
