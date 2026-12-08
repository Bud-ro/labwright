with Lw.Rows;        use Lw.Rows;
with Lw.Maps;        use Lw.Maps;
with Lw.Types;       use Lw.Types;
with Lw.Table_Rows;  use Lw.Table_Rows;
with Lw.Object_Work; use Lw.Object_Work;
with Lw.Text_Work;   use Lw.Text_Work;
with Lw.Link_Paths;  use Lw.Link_Paths;
with Lw.Summaries;   use Lw.Summaries;

package Lw.Derived_Calls with
  Always_Terminates
is

   Last : constant := Index'Last;

   subtype All_Bytes is Bytes (0 .. Last);
   subtype All_Words is Words (0 .. Last);
   subtype All_Keys is Keys (0 .. Last);
   subtype All_Sections is Section_Table (0 .. Last);
   subtype All_Heaps is Heap_Table (0 .. Last);
   subtype All_Records is Record_Table (0 .. Last);
   subtype All_Types is Type_Table (0 .. Last);
   subtype All_Word_Rows is Word_Table (0 .. Last);
   subtype All_Pools is Pool_Table (0 .. Last);
   subtype All_Heap_Types is Heap_Types_Table (0 .. Last);
   subtype All_Objects is Object_Row_Array (0 .. Last);
   subtype All_Classes is Class_Row_Array (0 .. Last);
   subtype All_References is Reference_Row_Array (0 .. Last);
   subtype All_Work is Work_Array (0 .. Last);
   subtype All_Scopes is Scope_Array (0 .. Last);
   subtype All_Font_Tables is Font_Table_Row_Array (0 .. Last);
   subtype All_Fonts is Font_Row_Array (0 .. Last);
   subtype All_Text_Work is Text_Work_Array (0 .. Last);
   subtype All_Found is Found_Array (0 .. Last);
   subtype All_Runs is Run_Array (0 .. Last);
   subtype All_Text_Scopes is Text_Scope_Array (0 .. Last);
   subtype All_Object_Texts is Object_Text_Row_Array (0 .. Last);
   subtype All_Labels is Label_Row_Array (0 .. Last);
   subtype All_Text_Runs is Text_Run_Row_Array (0 .. Last);
   subtype All_Text_Rows is Text_Table (0 .. Last);
   subtype All_Views is Type_View_Row_Array (0 .. Last);
   subtype All_Members is Type_Member_Row_Array (0 .. Last);
   subtype All_Links is Link_Row_Array (0 .. Last);
   subtype All_Link_Parts is Link_Part_Row_Array (0 .. Last);
   subtype All_Link_Names is Dependency_Name_Row_Array (0 .. Last);
   subtype All_Link_Paths is Link_Path_Row_Array (0 .. Last);
   subtype All_Versions is Version_Row_Array (0 .. Last);
   subtype All_Blocks is Text_Block_Row_Array (0 .. Last);
   subtype All_Link_Lists is Lw.Summaries.Link_List_Row_Array (0 .. Last);
   subtype One_Summary is Summary_Row_Array (0 .. 0);

   type Scratch is (Work_Scratch, Scope_Scratch, Text_Work_Scratch, Found_Scratch, Run_Scratch, Text_Scope_Scratch);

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
      Classes          : All_Classes;
      Class_Count      : U64;
      Object_Rows      : in out All_Objects;
      Reference_Rows   : in out All_References;
      Work             : in out All_Work;
      Scopes           : in out All_Scopes;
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
      Object_Rows       : All_Objects;
      Object_Count      : U64;
      Font_Tables       : All_Font_Tables;
      Font_Table_Count  : U64;
      Fonts             : All_Fonts;
      Font_Count        : U64;
      Work              : in out All_Text_Work;
      Found             : in out All_Found;
      Key               : in out All_Keys;
      Order             : in out All_Words;
      Found_Cap         : U64;
      Runs              : in out All_Runs;
      Scopes            : in out All_Text_Scopes;
      Run_Cap           : U64;
      Texts_Out         : in out All_Object_Texts;
      Labels_Out        : in out All_Labels;
      Runs_Out          : in out All_Text_Runs;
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
      Views        : in out All_Views;
      Members      : in out All_Members;
      Member_Cap   : U64;
      Member_Count : out U64;
      State        : out U32)
   with Export, Convention => C, External_Name => "lw_spark_type_views";

   procedure Link_Bound
     (Links : All_Links; Link_Count : U64; Parts : All_Link_Parts; Part_Count : U64; Paths : out U64;
      Components : out U64)
   with Export, Convention => C, External_Name => "lw_spark_link_bound";

   procedure Link_Rows
     (Links      : All_Links;
      Link_Count : U64;
      Parts      : All_Link_Parts;
      Part_Count : U64;
      Pool       : All_Bytes;
      Pool_Len   : U64;
      Names      : in out All_Link_Names;
      Paths      : in out All_Link_Paths;
      Path_Cap   : U64;
      Texts      : in out All_Text_Rows;
      Text_Cap   : U64;
      Path_Count : out U64;
      Text_Count : out U64;
      State      : out U32)
   with Export, Convention => C, External_Name => "lw_spark_links";

   procedure Library_Bound
     (Sections : All_Sections; Section_Count : U64; Blocks : All_Blocks; Block_Count : U64; Bound : out U64)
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
      Versions         : All_Versions;
      Version_Count    : U64;
      Font_Tables      : All_Font_Tables;
      Font_Table_Count : U64;
      Fonts            : All_Fonts;
      Font_Count       : U64;
      Blocks           : All_Blocks;
      Block_Count      : U64;
      Link_Lists       : All_Link_Lists;
      Link_List_Count  : U64;
      Object_Rows      : All_Objects;
      Object_Count     : U64;
      Link_Texts       : All_Text_Rows;
      Link_Text_Count  : U64;
      Summary_Out      : out One_Summary;
      Texts_Out        : in out All_Text_Rows;
      Text_Cap         : U64;
      Text_Made        : out U64;
      State            : out U32)
   with Export, Convention => C, External_Name => "lw_spark_summary";

end Lw.Derived_Calls;
