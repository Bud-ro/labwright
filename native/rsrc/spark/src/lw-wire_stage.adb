with Lw.Graph_Query; use Lw.Graph_Query;
with Lw.Wire_Build;
with Lw.Wire_Links;
with Lw.Draw_Filter;
with Lw.Place;

package body Lw.Wire_Stage is

   procedure Mark_Drawn (Objects : Object_Row_Array; Hidden : Flag_Array; Drawn : out Flag_Array) with
     Pre => Objects'First = 0 and then Hidden'First = 0 and then Hidden'Length = Objects'Length
       and then Drawn'First = 0 and then Drawn'Length = Objects'Length
   is
   begin
      for R in Drawn'Range loop
         Drawn (R) := In_Diagram (Objects, R) and then Lw.Draw_Filter.Drawable (Objects, Hidden, R);
      end loop;
   end Mark_Drawn;

   procedure Run
     (Records    : Record_Array;
      Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Types      : Type_Array;
      Pools      : Pool_Array;
      Words      : Word_Array;
      Texts      : Text_Array;
      Attach_Of  : U32_Array;
      Predates   : Boolean;
      Slots      : Slot_Array;
      Wires      : in out Wire_Row_Array;
      Ends       : in out Wire_End_Row_Array;
      Paths      : in out Path_Array;
      Nodes      : in out Path_Node_Array;
      Wire_Of    : in out U32_Array;
      Hidden     : in out Flag_Array;
      Sums       : in out Sum_Array;
      Visible    : in out Flag_Array;
      Drawn      : in out Flag_Array;
      Parent     : in out U32_Array;
      Table      : in out Meeting_Array;
      Cover_L    : in out Heap_Item_Array;
      Icon_L     : in out Heap_Item_Array;
      Furn_L     : in out Heap_Item_Array;
      Shell_L    : in out Heap_Item_Array;
      Segs       : in out Wire_Segment_Row_Array;
      N          : out Wire_Counts)
   is
      S      : Lw.Wire_Build.Wire_State;
      Ok     : Boolean;
      Lists  : Counts;
      Made   : Length;
   begin
      N := (Wires => 0, Ends => 0, Segments => 0, Full => False, Failed => True);
      Lw.Wire_Build.Build
        (Records, Pool, Objects, Facts, Ref_Rows, References, Key, Order, Attach_Of, Predates, Slots, Wires, Ends,
         Paths, Nodes, Wire_Of, S);
      if S.Failed then
         N.Full := True;
         return;
      end if;
      Lw.Wire_Links.Link
        (Pool, Objects, Facts, Ref_Rows, References, Key, Order, Types, Pools, Words, Texts, Slots,
         Wires (0 .. S.Wires - 1), Ends (0 .. S.Ends - 1));
      Hidden_Frames (Objects, Facts, Sums, Hidden);
      Visible_Wires
        (Pool, Objects, Facts, Attach_Of, Predates, Hidden, Wires (0 .. S.Wires - 1), Ends (0 .. S.Ends - 1),
         Visible (0 .. S.Wires - 1));
      Patch_Anchors
        (Pool, Objects, Facts, Attach_Of, Predates, Hidden, Wires (0 .. S.Wires - 1), Paths (0 .. S.Wires - 1),
         Ends (0 .. S.Ends - 1));
      Join
        (Pool, Objects, Facts, Attach_Of, Predates, Types, Pools, Words, Paths (0 .. S.Wires - 1),
         Nodes (0 .. S.Nodes - 1), Visible (0 .. S.Wires - 1), Ends (0 .. S.Ends - 1), Wires (0 .. S.Wires - 1),
         Parent (Parent'First .. Parent'First + S.Wires - 1), Table, Ok);
      if not Ok then
         N.Full := True;
         return;
      end if;
      Mark_Drawn (Objects, Hidden, Drawn);
      Build_Lists (Objects, Facts, Drawn, Cover_L, Icon_L, Furn_L, Shell_L, Lists);
      Lw.Place.Finish
        (Records, Pool, Objects, Facts, Attach_Of, Predates, Cover_L, Icon_L, Furn_L, Shell_L, Lists,
         Paths (0 .. S.Wires - 1), Nodes (0 .. S.Nodes - 1), Wires (0 .. S.Wires - 1), Ends (0 .. S.Ends - 1), Segs,
         Made, Ok);
      if not Ok then
         N.Full := True;
         return;
      end if;
      N := (Wires => S.Wires, Ends => S.Ends, Segments => Made, Full => False, Failed => False);
   end Run;

end Lw.Wire_Stage;
