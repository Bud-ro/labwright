with Lw.Graph_Ids;   use Lw.Graph_Ids;
with Lw.Graph_Query; use Lw.Graph_Query;

package body Lw.Node_Links is

   procedure Index_Slots
     (Objects    : Object_Row_Array;
      Structures : Structure_Row_Array;
      Frames     : Frame_Row_Array;
      Slots      : out Slot_Array)
   is
      Controls : Length := 0;
   begin
      Slots := [others => Blank_Slot];
      for K in Structures'Range loop
         if Big (Structures (K).Object) < Slots'Length then
            Slots (Big (Structures (K).Object)).Structure_Of := U32 (K - Structures'First);
         end if;
      end loop;
      for K in Frames'Range loop
         if Big (Frames (K).Object) < Slots'Length then
            Slots (Big (Frames (K).Object)).Frame_Of := U32 (K - Frames'First);
         end if;
      end loop;
      for R in Objects'Range loop
         pragma Loop_Invariant (Controls <= R);
         if not In_Diagram (Objects, R) and then Of_Class (Class_Of (Objects, R), Dco) then
            Slots (R).Control_Of := U32 (Controls);
            Controls := Controls + 1;
         end if;
      end loop;
   end Index_Slots;

   procedure Wire_Ends
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Slots      : Slot_Array;
      Terms      : in out Terminal_Row_Array;
      R          : Big;
      Wire       : U32)
   with
     Pre => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order) and then Has_Row (Objects, R)
       and then Slots'First = 0 and then Slots'Length = Objects'Length and then Terms'First = 0
   is
      Stop : constant Big := Big'Min (Big (Facts (R).Ref_End), Ref_Rows'Length);
      K    : Big;
      E    : Maybe_Row;
      T    : U32;
   begin
      for At_Ref in Big (Facts (R).Ref_First) .. Stop - 1 loop
         K := Big (Ref_Rows (At_Ref));
         if K < References'Length and then References (K).Kind = Ref_Value (Child_Ref) then
            E := Find_Near (Objects, Facts, Key, Order, R, References (K).Target_Oid);
            if E /= No_Row then
               T := Slots (E).Terminal_Of;
               if T /= None and then Big (T) < Terms'Length and then Terms (Big (T)).Wire = None then
                  Terms (Big (T)).Wire := Wire;
               end if;
            end if;
         end if;
      end loop;
   end Wire_Ends;

   procedure Wire_Terminals
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Slots      : Slot_Array;
      Terms      : in out Terminal_Row_Array)
   is
      Wires : Length := 0;
   begin
      for R in Objects'Range loop
         pragma Loop_Invariant (Wires <= R);
         if In_Diagram (Objects, R) and then Of_Class (Class_Of (Objects, R), Signal) then
            Wire_Ends (Objects, Facts, Ref_Rows, References, Key, Order, Slots, Terms, R, U32 (Wires));
            Wires := Wires + 1;
         end if;
      end loop;
   end Wire_Terminals;

   procedure Panel_Controls
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Slots      : Slot_Array;
      Nodes      : in out Node_Row_Array)
   is
      Found : Boolean;
      Oid   : U32;
      R     : Big;
      D     : Maybe_Row;
   begin
      for K in Nodes'Range loop
         if Nodes (K).Kind = Lw.Node_Work.Code (Panel_Terminal_Node) and then Big (Nodes (K).Object) < Objects'Length
         then
            R := Big (Nodes (K).Object);
            First_Ref (Facts, Ref_Rows, References, R, Ref_Value (Dco_Ref), Found, Oid);
            if Found then
               D := Find (Objects, Key, Order, Oid);
               if D /= No_Row then
                  Nodes (K).What := Slots (D).Control_Of;
               end if;
            end if;
         end if;
      end loop;
   end Panel_Controls;

end Lw.Node_Links;
