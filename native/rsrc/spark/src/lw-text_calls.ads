with Lw.Rows;       use Lw.Rows;
with Lw.Types;      use Lw.Types;
with Lw.Maps;       use Lw.Maps;
with Lw.Table_Rows; use Lw.Table_Rows;
with Lw.Utf8_Texts; use Lw.Utf8_Texts;
with Lw.Code_Pages; use Lw.Code_Pages;

package Lw.Text_Calls with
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
   subtype All_Types is Type_Table (0 .. Last);
   subtype All_Word_Rows is Word_Table (0 .. Last);
   subtype All_Text_Rows is Text_Table (0 .. Last);
   subtype All_Pools is Pool_Table (0 .. Last);
   subtype All_Maps is Map_Table (0 .. Last);
   subtype All_Entries is Entry_Table (0 .. Last);
   subtype All_Heap_Types is Heap_Types_Table (0 .. Last);
   subtype All_Spans is Span_Array (0 .. Last);
   subtype All_Utf8_Texts is Utf8_Text_Row_Array (0 .. Last);
   subtype All_Coverage is Coverage_Row_Array (0 .. Last);
   subtype All_Attributes is Attribute_Row_Array (0 .. Last);
   subtype Code_Page_Stream is Bytes (0 .. Stream_Len - 1);
   subtype Code_Page_Planes is Bytes (0 .. Planes_Len - 1);

   type Code_Page_Size is (Stream_Size, Planes_Size, Table_Words);

   procedure Code_Page_Sizes (Sizes : in out All_Words) with
     Export, Convention => C, External_Name => "lw_spark_code_page_sizes";

   procedure Code_Pages
     (Stream : out Code_Page_Stream; Planes : out Code_Page_Planes; Table : out Page_Table; State : out U32)
   with Export, Convention => C, External_Name => "lw_spark_code_pages";

   procedure Utf8_Spans
     (Spans    : in out All_Spans;
      Count    : U64;
      Pool     : All_Bytes;
      Pool_Len : U64;
      Keys     : in out All_Keys;
      Order    : in out All_Words;
      Kept     : out U64;
      Bound    : out U64)
   with Export, Convention => C, External_Name => "lw_spark_utf8_spans";

   procedure Utf8_Texts
     (Table     : Page_Table;
      Spans     : All_Spans;
      Kept      : U64;
      Pool      : All_Bytes;
      Pool_Len  : U64;
      Encoding  : U32;
      Rows      : in out All_Utf8_Texts;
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
      Attributes       : All_Attributes;
      Attribute_Count  : U64;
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
      Rows             : in out All_Coverage;
      State            : out U32)
   with Export, Convention => C, External_Name => "lw_spark_coverage";

end Lw.Text_Calls;
