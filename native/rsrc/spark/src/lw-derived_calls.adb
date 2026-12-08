with Lw.Objects;
with Lw.Texts;
with Lw.Type_Views;

package body Lw.Derived_Calls is

   Valid_State   : constant U32 := 0;
   Invalid_State : constant U32 := 1;

   function Counted (Count : U64) return Boolean is (Count <= U32_Last);

   function Last_Of (Count : U64) return Big is (Big (Count) - 1) with
     Pre => Counted (Count);

   procedure Scratch_Sizes (Sizes : in out All_Words) is
   begin
      Sizes (Scratch'Pos (Work_Scratch)) := Work_Array'Component_Size / 8;
      Sizes (Scratch'Pos (Scope_Scratch)) := Scope_Array'Component_Size / 8;
      Sizes (Scratch'Pos (Text_Work_Scratch)) := Text_Work_Array'Component_Size / 8;
      Sizes (Scratch'Pos (Found_Scratch)) := Found_Array'Component_Size / 8;
      Sizes (Scratch'Pos (Run_Scratch)) := Run_Array'Component_Size / 8;
      Sizes (Scratch'Pos (Text_Scope_Scratch)) := Text_Scope_Array'Component_Size / 8;
   end Scratch_Sizes;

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
   is
      Objects_Made : Big;
      Refs_Made    : Big;
      Ok           : Boolean;
   begin
      Object_Count := 0;
      Reference_Count := 0;
      State := Invalid_State;
      if not (Counted (Section_Count) and then Counted (Heap_Count) and then Counted (Record_Count)
              and then Counted (Pool_Len) and then Counted (Word_Count) and then Counted (Type_Count)
              and then Counted (Pool_Count) and then Counted (Heap_Types_Count) and then Counted (Class_Count)
              and then Counted (Cap))
      then
         return;
      end if;
      Lw.Objects.Compute
        (Sections (0 .. Last_Of (Section_Count)), Heaps (0 .. Last_Of (Heap_Count)),
         Records (0 .. Last_Of (Record_Count)), Pool (0 .. Last_Of (Pool_Len)), Word_Rows (0 .. Last_Of (Word_Count)),
         Type_Rows (0 .. Last_Of (Type_Count)), Pools (0 .. Last_Of (Pool_Count)),
         Heap_Types (0 .. Last_Of (Heap_Types_Count)), Classes (0 .. Last_Of (Class_Count)), Object_Rows (0 .. Last_Of (Cap)),
         Work (0 .. Last_Of (Cap)), Reference_Rows (0 .. Last_Of (Cap)), Scopes (0 .. Last_Of (Cap)),
         Key (0 .. Last_Of (Cap)), Order (0 .. Last_Of (Cap)), Objects_Made, Refs_Made, Ok);
      if Ok then
         Object_Count := U64 (Objects_Made);
         Reference_Count := U64 (Refs_Made);
         State := Valid_State;
      end if;
   end Objects;

   procedure Text_Bound (Records : All_Records; Record_Count : U64; Bound : out U64) is
   begin
      Bound := 0;
      if Counted (Record_Count) then
         Bound := U64 (Lw.Texts.Found_Bound (Records (0 .. Last_Of (Record_Count))));
      end if;
   end Text_Bound;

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
   is
      Made : Lw.Texts.Text_Counts;
      Ok   : Boolean;
   begin
      Text_Count := 0;
      Label_Count := 0;
      Run_Count := 0;
      State := Invalid_State;
      if not (Counted (Section_Count) and then Counted (Heap_Count) and then Counted (Record_Count)
              and then Counted (Pool_Len) and then Counted (Object_Count) and then Counted (Font_Table_Count)
              and then Counted (Font_Count) and then Counted (Found_Cap) and then Counted (Run_Cap))
      then
         return;
      end if;
      Lw.Texts.Compute
        (Sections (0 .. Last_Of (Section_Count)), Heaps (0 .. Last_Of (Heap_Count)),
         Records (0 .. Last_Of (Record_Count)), Pool (0 .. Last_Of (Pool_Len)),
         Object_Rows (0 .. Last_Of (Object_Count)), Font_Tables (0 .. Last_Of (Font_Table_Count)),
         Fonts (0 .. Last_Of (Font_Count)), Work (0 .. Last_Of (Object_Count)), Found (0 .. Last_Of (Found_Cap)),
         Key (0 .. Last_Of (Found_Cap)), Order (0 .. Last_Of (Found_Cap)), Runs (0 .. Last_Of (Run_Cap)),
         Scopes (0 .. Last_Of (Run_Cap)), Texts_Out (0 .. Last_Of (Found_Cap)),
         Labels_Out (0 .. Last_Of (Object_Count)), Runs_Out (0 .. Last_Of (Run_Cap)), Made, Ok);
      if Ok then
         Text_Count := U64 (Made.Texts);
         Label_Count := U64 (Made.Labels);
         Run_Count := U64 (Made.Runs);
         State := Valid_State;
      end if;
   end Texts;

   procedure View_Bound
     (Type_Rows : All_Types; Type_Count : U64; Word_Rows : All_Word_Rows; Word_Count : U64; Bound : out U64) is
   begin
      Bound := 0;
      if Counted (Type_Count) and then Counted (Word_Count) then
         Bound :=
           U64 (Lw.Type_Views.Member_Bound (Type_Rows (0 .. Last_Of (Type_Count)), Word_Rows (0 .. Last_Of (Word_Count))));
      end if;
   end View_Bound;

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
   is
      Made : Length;
      Ok   : Boolean;
   begin
      Member_Count := 0;
      State := Invalid_State;
      if not (Counted (Type_Count) and then Counted (Word_Count) and then Counted (Pool_Count)
              and then Counted (Member_Cap))
      then
         return;
      end if;
      Lw.Type_Views.Build
        (Type_Rows (0 .. Last_Of (Type_Count)), Word_Rows (0 .. Last_Of (Word_Count)), Pools (0 .. Last_Of (Pool_Count)),
         Views (0 .. Last_Of (Type_Count)), Members (0 .. Last_Of (Member_Cap)), Made, Ok);
      if Ok then
         Member_Count := U64 (Made);
         State := Valid_State;
      end if;
   end Type_Views;

   procedure Link_Bound
     (Links : All_Links; Link_Count : U64; Parts : All_Link_Parts; Part_Count : U64; Paths : out U64;
      Components : out U64)
   is
      P, C : Length;
   begin
      Paths := 0;
      Components := 0;
      if Counted (Link_Count) and then Counted (Part_Count) then
         Bounds (Links (0 .. Last_Of (Link_Count)), Parts (0 .. Last_Of (Part_Count)), P, C);
         Paths := U64 (P);
         Components := U64 (C);
      end if;
   end Link_Bound;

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
   is
      Made : Link_Counts;
   begin
      Path_Count := 0;
      Text_Count := 0;
      State := Invalid_State;
      if not (Counted (Link_Count) and then Counted (Part_Count) and then Counted (Pool_Len) and then Counted (Path_Cap)
              and then Counted (Text_Cap))
      then
         return;
      end if;
      Lw.Link_Paths.Names
        (Links (0 .. Last_Of (Link_Count)), Parts (0 .. Last_Of (Part_Count)), Names (0 .. Last_Of (Link_Count)));
      Lw.Link_Paths.Paths
        (Links (0 .. Last_Of (Link_Count)), Parts (0 .. Last_Of (Part_Count)), Pool (0 .. Last_Of (Pool_Len)),
         Paths (0 .. Last_Of (Path_Cap)), Texts (0 .. Last_Of (Text_Cap)), Made);
      Path_Count := U64 (Made.Paths);
      Text_Count := U64 (Made.Parts);
      State := Valid_State;
   end Link_Rows;

   procedure Library_Bound
     (Sections : All_Sections; Section_Count : U64; Blocks : All_Blocks; Block_Count : U64; Bound : out U64) is
   begin
      Bound := 0;
      if Counted (Section_Count) and then Counted (Block_Count) then
         Bound := U64 (Lw.Summaries.Library_Bound (Sections (0 .. Last_Of (Section_Count)),
                                                   Blocks (0 .. Last_Of (Block_Count))));
      end if;
   end Library_Bound;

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
   is
      Made : Length;
   begin
      Summary_Out := [others => (Name => (0, 0), Title => (0, 0), Version => None, Major => 0, Minor => 0, Patch => 0,
                                 Libraries_First => 0, Libraries_Count => 0, Diagram => None, Panel => None,
                                 Text_Encoding => 0, Text_Encoding_Basis => 0)];
      Text_Made := 0;
      State := Invalid_State;
      if not (Counted (Section_Count) and then Counted (Heap_Count) and then Counted (Record_Count)
              and then Counted (Pool_Len) and then Counted (Text_Count) and then Counted (Type_Count)
              and then Counted (Version_Count) and then Counted (Font_Table_Count) and then Counted (Font_Count)
              and then Counted (Block_Count) and then Counted (Link_List_Count) and then Counted (Object_Count)
              and then Counted (Text_Cap) and then Link_Text_Count <= Text_Cap)
      then
         return;
      end if;
      for K in 0 .. Last_Of (Link_Text_Count) loop
         Texts_Out (K) := Link_Texts (K);
      end loop;
      Lw.Summaries.Build
        (Sections (0 .. Last_Of (Section_Count)), Heaps (0 .. Last_Of (Heap_Count)),
         Records (0 .. Last_Of (Record_Count)), Pool (0 .. Last_Of (Pool_Len)), Text_Rows (0 .. Last_Of (Text_Count)),
         Type_Rows (0 .. Last_Of (Type_Count)), Versions (0 .. Last_Of (Version_Count)),
         Font_Tables (0 .. Last_Of (Font_Table_Count)), Fonts (0 .. Last_Of (Font_Count)),
         Blocks (0 .. Last_Of (Block_Count)), Link_Lists (0 .. Last_Of (Link_List_Count)),
         Object_Rows (0 .. Last_Of (Object_Count)), Big (Link_Text_Count), Summary_Out (0),
         Texts_Out (Big (Link_Text_Count) .. Last_Of (Text_Cap)), Made);
      Text_Made := Link_Text_Count + U64 (Made);
      State := Valid_State;
   end Summary;

end Lw.Derived_Calls;
