with Lw;            use Lw;
with Lw.Rows;       use Lw.Rows;
with Lw.Table_Rows; use Lw.Table_Rows;

package body Pane_Laws is

   package Controls is new Rows_Of (Control_Row, T_Control);
   package Objects is new Rows_Of (Object_Row, T_Object);
   package Slots is new Rows_Of (Pane_Slot_Row, T_Pane_Slot);
   package Type_Rows is new Rows_Of (Type_Row, T_Type);

   Heap_Panel : constant := 1;
   Code_Void : constant := 0;

   function Last (N : U32) return Row_Index'Base is (Row_Index'Base (N) - 1);

   function Tables (List : Table_List) return Table_List_Ref is (new Table_List'(List));

   procedure Controls_On_Panels (C : in out Context) is
      Nk, No, Np : U32;
      K          : constant Controls.Row_Access := Controls.Get (C, Nk);
      O          : constant Objects.Row_Access := Objects.Get (C, No);
      P          : constant Slots.Row_Access := Slots.Get (C, Np);
   begin
      for I in 0 .. Last (Nk) loop
         if O (Row_Index (K (I).Object)).Heap /= Heap_Panel then
            Fail (C, T_Control, U32 (I), "object " & Img (U64 (K (I).Object)) & " is not on a panel");
         end if;
         if K (I).Display /= None and then O (Row_Index (K (I).Display)).Heap /= Heap_Panel then
            Fail (C, T_Control, U32 (I), "display " & Img (U64 (K (I).Display)) & " is not on a panel");
         end if;
         if K (I).Pane_Terminal /= None
           and then (K (I).Pane_Terminal >= Np or else P (Row_Index (K (I).Pane_Terminal)).Control /= U32 (I))
         then
            Fail (C, T_Control, U32 (I), "pane slot " & Img (U64 (K (I).Pane_Terminal)) & " does not name it back");
         end if;
      end loop;
      for I in 0 .. Last (Np) loop
         if P (I).Control /= None and then K (Row_Index (P (I).Control)).Pane_Terminal /= U32 (I) then
            Fail (C, T_Pane_Slot, U32 (I), "control " & Img (U64 (P (I).Control)) & " is at pane slot "
                  & Img (U64 (K (Row_Index (P (I).Control)).Pane_Terminal)));
         end if;
      end loop;
   end Controls_On_Panels;

   procedure Pane_Slots_Bound (C : in out Context) is
      Np, Nt : U32;
      P      : constant Slots.Row_Access := Slots.Get (C, Np);
      T      : constant Type_Rows.Row_Access := Type_Rows.Get (C, Nt);
   begin
      for I in 0 .. Last (Np) loop
         if P (I).Type_Of /= None and then T (Row_Index (P (I).Type_Of)).Code /= Code_Void and then P (I).Control = None
         then
            Fail (C, T_Pane_Slot, U32 (I), "type " & Img (U64 (P (I).Type_Of)) & " and no control");
         end if;
      end loop;
   end Pane_Slots_Bound;

   procedure Pane_Slot_Types_Agree (C : in out Context) is
      Nk, Np : U32;
      K      : constant Controls.Row_Access := Controls.Get (C, Nk);
      P      : constant Slots.Row_Access := Slots.Get (C, Np);
   begin
      for I in 0 .. Last (Np) loop
         if P (I).Control /= None and then P (I).Type_Of /= None
           and then K (Row_Index (P (I).Control)).Type_Of /= P (I).Type_Of
         then
            Fail (C, T_Pane_Slot, U32 (I), "type " & Img (U64 (P (I).Type_Of)) & ", its control "
                  & Img (U64 (P (I).Control)) & " type " & Img (U64 (K (Row_Index (P (I).Control)).Type_Of)));
         end if;
      end loop;
   end Pane_Slot_Types_Agree;

   procedure Pane_Slot_Labels_Agree (C : in out Context) is
      Nk, Np, Nt : U32;
      K          : constant Controls.Row_Access := Controls.Get (C, Nk);
      P          : constant Slots.Row_Access := Slots.Get (C, Np);
      T          : constant Type_Rows.Row_Access := Type_Rows.Get (C, Nt);
   begin
      for I in 0 .. Last (Np) loop
         if P (I).Control /= None and then P (I).Type_Of /= None and then K (Row_Index (P (I).Control)).Type_Of /= None
         then
            declare
               A : constant String := Text (C, T (Row_Index (P (I).Type_Of)).Label);
               B : constant String := Text (C, T (Row_Index (K (Row_Index (P (I).Control)).Type_Of)).Label);
            begin
               if A /= B then
                  Fail (C, T_Pane_Slot, U32 (I), "labelled """ & A & """, its control's type """ & B & """");
               end if;
            end;
         end if;
      end loop;
   end Pane_Slot_Labels_Agree;

   function Pane_Laws return Law_List is
     [(Name => S ("controls_on_panels"),
       Statement => S ("every control and its display are panel objects, and a control and its pane slot name each other"),
       Needs => Tables ([T_Control, T_Object, T_Pane_Slot]), Check => Controls_On_Panels'Access, others => <>),
      (Name => S ("pane_slots_bound"), Statement => S ("every connector pane slot of a non-void type is wired to a control"),
       Needs => Tables ([T_Pane_Slot, T_Type]), Check => Pane_Slots_Bound'Access, Expect_Documents => 116,
       Expect_Violations => 510,
       Reason => S ("connector pane slots of a non-void type that the library binds to no control; the old suite's 87 VIs and 366 slots are among them"),
       others => <>),
      (Name => S ("pane_slot_types_agree"), Statement => S ("a pane slot and its control have the same type"),
       Needs => Tables ([T_Pane_Slot, T_Control]), Check => Pane_Slot_Types_Agree'Access, Expect_Documents => 70,
       Expect_Violations => 333,
       Reason => S ("a pane slot and its control name different type rows of the same label; whether the rows describe one type is not yet decided"),
       others => <>),
      (Name => S ("pane_slot_labels_agree"),
       Statement => S ("a pane slot's type and its control's type have the same label"),
       Needs => Tables ([T_Pane_Slot, T_Control, T_Type]), Check => Pane_Slot_Labels_Agree'Access, others => <>)];

end Pane_Laws;
