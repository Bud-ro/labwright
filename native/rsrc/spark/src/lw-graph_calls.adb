with Lw.Graph_Context;
with Lw.Structures;
with Lw.Constants;
with Lw.Controls;
with Lw.Node_Paths;
with Lw.Types;     use Lw.Types;

package body Lw.Graph_Calls is

   Valid_State   : constant U32 := 0;
   Invalid_State : constant U32 := 1;

   function Counted (Count : U64) return Boolean is (Count <= U32_Last);

   function Last_Of (Count : U64) return Big is (Big (Count) - 1) with
     Pre => Counted (Count);

   function Slot (T : Table_Id) return Big is (Table_Id'Pos (T));

   function All_Counted (Counts : Count_Slots) return Boolean is (for all C of Counts => Counted (C));

   procedure Scratch_Sizes (Sizes : in out All_Words) is
   begin
      Sizes (Graph_Scratch'Pos (Facts_Scratch)) := Facts_Array'Component_Size / 8;
      Sizes (Graph_Scratch'Pos (Graph_Scope_Scratch)) := Graph_Scope_Array'Component_Size / 8;
      Sizes (Graph_Scratch'Pos (Selector_Scratch)) := Selector_Array'Component_Size / 8;
      Sizes (Graph_Scratch'Pos (Pool_String_Scratch)) := Pool_String_Array'Component_Size / 8;
      Sizes (Graph_Scratch'Pos (Node_Path_Scratch)) := Lw.Path_Parts.Node_Path_Array'Component_Size / 8;
   end Scratch_Sizes;

   procedure Structures
     (Counts     : Count_Slots;
      Sections   : All_Sections;
      Heaps      : All_Heaps;
      Records    : All_Records;
      Pool       : All_Bytes;
      Objects    : All_Objects;
      References : All_References;
      Facts      : in out All_Facts;
      Ref_Rows   : in out All_Words;
      Scopes     : in out All_Graph_Scopes;
      Key        : in out All_Keys;
      Order      : in out All_Words;
      Frame_List : in out All_Words;
      Sel        : in out All_Selectors;
      Strings    : in out All_Pool_Strings;
      Frame_Of   : in out All_Words;
      Structs    : in out All_Structures;
      Frames     : in out All_Frames;
      Ranges     : in out All_Ranges;
      Made       : in out Count_Slots;
      State      : out U32)
   is
      N_Objects  : U64;
      N_Records  : U64;
      Ok         : Boolean;
      Counts_Out : Lw.Structures.Structure_Counts;
   begin
      State := Invalid_State;
      if not All_Counted (Counts) then
         return;
      end if;
      N_Objects := Counts (Slot (T_Object));
      N_Records := Counts (Slot (T_Record));
      Lw.Graph_Context.Build
        (Sections (0 .. Last_Of (Counts (Slot (T_Section)))), Heaps (0 .. Last_Of (Counts (Slot (T_Heap)))),
         Records (0 .. Last_Of (N_Records)), Pool (0 .. Last_Of (Counts (Pool_Slot))),
         Objects (0 .. Last_Of (N_Objects)),
         References (0 .. Last_Of (Counts (Slot (T_Reference)))), Facts (0 .. Last_Of (N_Objects)),
         Ref_Rows (0 .. Last_Of (Counts (Slot (T_Reference)))), Scopes (0 .. Last_Of (N_Records)),
         Key (0 .. Last_Of (N_Objects)), Order (0 .. Last_Of (N_Objects)), Ok);
      if not Ok then
         return;
      end if;
      Lw.Structures.Build
        (Records (0 .. Last_Of (N_Records)), Pool (0 .. Last_Of (Counts (Pool_Slot))), Objects (0 .. Last_Of (N_Objects)),
         Facts (0 .. Last_Of (N_Objects)), Frame_List (0 .. Last_Of (N_Objects)), Sel (0 .. Last_Of (N_Records)),
         Strings (0 .. Last_Of (N_Records)), Frame_Of (0 .. Last_Of (N_Objects)), Structs (0 .. Last_Of (N_Objects)),
         Frames (0 .. Last_Of (N_Objects)), Ranges (0 .. Last_Of (N_Records)), Counts_Out);
      if Counts_Out.Failed then
         return;
      end if;
      Made (Slot (T_Structure)) := U64 (Counts_Out.Structures);
      Made (Slot (T_Frame)) := U64 (Counts_Out.Frames);
      Made (Slot (T_Case_Range)) := U64 (Counts_Out.Ranges);
      State := Valid_State;
   end Structures;

   procedure Copy_Texts
     (From : Text_Array; Count : Length; Texts : in out Text_Array; P : in out Lw.Path_Parts.Part_State)
   with
     Pre  => From'First = 0 and then Texts'First = 0 and then P.Made <= Texts'Length,
     Post => P.Made <= Texts'Length
   is
   begin
      if Count > From'Length or else Count > Texts'Length - P.Made then
         P.Failed := True;
         return;
      end if;
      for K in 0 .. Count - 1 loop
         Texts (P.Made + K) := From (K);
      end loop;
      P.Made := P.Made + Count;
   end Copy_Texts;

   procedure Join_Texts
     (Records   : Record_Table;
      Pool      : Bytes;
      Objects   : Object_Row_Array;
      Facts     : Facts_Array;
      Prefix    : Text_Array;
      Items     : Text_Array;
      Item_N    : Length;
      Parts     : Text_Array;
      Part_N    : Length;
      Texts     : in out Text_Array;
      Paths     : out Lw.Path_Parts.Node_Path_Array;
      P         : out Lw.Path_Parts.Part_State)
   with
     Pre => Pool'First = 0 and then Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length
       and then Prefix'First = 0 and then Items'First = 0 and then Parts'First = 0 and then Texts'First = 0
       and then Paths'First = 0 and then Paths'Length = Objects'Length
   is
   begin
      P := (Made => 0, Failed => False);
      Copy_Texts (Prefix, Prefix'Length, Texts, P);
      Copy_Texts (Items, Item_N, Texts, P);
      Lw.Node_Paths.Append_Parts (Records, Pool, Objects, Facts, Texts, P, Paths);
      Copy_Texts (Parts, Part_N, Texts, P);
   end Join_Texts;

   procedure Constants
     (Counts     : Count_Slots;
      Caps       : Count_Slots;
      Sections   : All_Sections;
      Heaps      : All_Heaps;
      Records    : All_Records;
      Pool       : All_Bytes;
      Objects    : All_Objects;
      References : All_References;
      Type_Rows  : All_Types;
      Word_Rows  : All_Word_Rows;
      Pools      : All_Pools;
      Facts      : in out All_Facts;
      Ref_Rows   : in out All_Words;
      Scopes     : in out All_Graph_Scopes;
      Key        : in out All_Keys;
      Order      : in out All_Words;
      Controls   : in out All_Controls;
      Items      : in out All_Text_Rows;
      Typed      : in out All_Words;
      Elements   : in out All_Constants;
      Dims       : in out All_Word_Rows;
      Parts      : in out All_Text_Rows;
      Rows       : in out All_Constants;
      Dims_Out   : in out All_Word_Rows;
      Parts_Out  : in out All_Text_Rows;
      Prefix     : All_Text_Rows;
      Texts_Out  : in out All_Text_Rows;
      Paths_Of   : in out All_Node_Paths;
      Made       : in out Count_Slots;
      State      : out U32)
   is
      N_Objects  : U64;
      N_Records  : U64;
      N_Refs     : U64;
      Ok         : Boolean;
      Control_N  : Lw.Controls.Control_Counts;
      Constant_N : Lw.Constants.Constant_Counts;
      Base       : Big;
      Paths      : Length;
      Joined     : Lw.Path_Parts.Part_State;
   begin
      State := Invalid_State;
      if not All_Counted (Counts) or else not All_Counted (Caps)
        or else Caps (Slot (T_Constant)) > U32_Last - Counts (Slot (T_Object))
        or else Counts (Slot (T_Derived_Text)) > U32_Last
      then
         return;
      end if;
      N_Objects := Counts (Slot (T_Object));
      N_Records := Counts (Slot (T_Record));
      N_Refs := Counts (Slot (T_Reference));
      Lw.Graph_Context.Build
        (Sections (0 .. Last_Of (Counts (Slot (T_Section)))), Heaps (0 .. Last_Of (Counts (Slot (T_Heap)))),
         Records (0 .. Last_Of (N_Records)), Pool (0 .. Last_Of (Counts (Pool_Slot))), Objects (0 .. Last_Of (N_Objects)),
         References (0 .. Last_Of (N_Refs)), Facts (0 .. Last_Of (N_Objects)), Ref_Rows (0 .. Last_Of (N_Refs)),
         Scopes (0 .. Last_Of (N_Records)), Key (0 .. Last_Of (N_Objects)), Order (0 .. Last_Of (N_Objects)), Ok);
      if not Ok then
         return;
      end if;
      Lw.Controls.Build
        (Records (0 .. Last_Of (N_Records)), Pool (0 .. Last_Of (Counts (Pool_Slot))), Objects (0 .. Last_Of (N_Objects)),
         Facts (0 .. Last_Of (N_Objects)), Ref_Rows (0 .. Last_Of (N_Refs)), References (0 .. Last_Of (N_Refs)),
         Key (0 .. Last_Of (N_Objects)), Order (0 .. Last_Of (N_Objects)), Controls (0 .. Last_Of (N_Objects)),
         Items (0 .. Last_Of (Caps (Slot (T_Control)))), Typed (0 .. Last_Of (N_Objects)), Control_N);
      if Control_N.Failed then
         State := Full_State;
         return;
      end if;
      Paths := Lw.Node_Paths.Count_Parts
        (Records (0 .. Last_Of (N_Records)), Pool (0 .. Last_Of (Counts (Pool_Slot))), Objects (0 .. Last_Of (N_Objects)),
         Facts (0 .. Last_Of (N_Objects)));
      Base := Big (Counts (Slot (T_Derived_Text))) + Control_N.Items + Paths;
      if Base > U32_Last then
         return;
      end if;
      Lw.Constants.Build
        (Records (0 .. Last_Of (N_Records)), Pool (0 .. Last_Of (Counts (Pool_Slot))), Objects (0 .. Last_Of (N_Objects)),
         Facts (0 .. Last_Of (N_Objects)), Type_Rows (0 .. Last_Of (Counts (Slot (T_Type)))),
         Word_Rows (0 .. Last_Of (Counts (Slot (T_Word)))), Pools (0 .. Last_Of (Counts (Slot (T_Type_Pool)))),
         Elements (0 .. Last_Of (Caps (Slot (T_Constant)))), Dims (0 .. Last_Of (Caps (Slot (T_Derived_Word)))),
         Parts (0 .. Last_Of (Caps (Slot (T_Derived_Text)))),
         Rows (0 .. Last_Of (Caps (Slot (T_Constant)) + N_Objects)),
         Dims_Out (0 .. Last_Of (Caps (Slot (T_Derived_Word)))), Parts_Out (0 .. Last_Of (Caps (Slot (T_Derived_Text)))),
         Base, Constant_N);
      if Constant_N.Failed then
         State := Full_State;
         return;
      end if;
      Join_Texts
        (Records (0 .. Last_Of (N_Records)), Pool (0 .. Last_Of (Counts (Pool_Slot))), Objects (0 .. Last_Of (N_Objects)),
         Facts (0 .. Last_Of (N_Objects)), Prefix (0 .. Last_Of (Counts (Slot (T_Derived_Text)))),
         Items (0 .. Last_Of (Caps (Slot (T_Control)))), Control_N.Items, Parts_Out (0 .. Last_Of (Caps (Slot (T_Derived_Text)))),
         Constant_N.Parts, Texts_Out (0 .. Last_Of (Caps (Joined_Slot))), Paths_Of (0 .. Last_Of (N_Objects)), Joined);
      if Joined.Failed then
         State := Full_State;
         return;
      end if;
      Made (Slot (T_Constant)) := U64 (Constant_N.Rows);
      Made (Slot (T_Derived_Word)) := U64 (Constant_N.Dims);
      Made (Slot (T_Derived_Text)) := U64 (Joined.Made);
      State := Valid_State;
   end Constants;

end Lw.Graph_Calls;
