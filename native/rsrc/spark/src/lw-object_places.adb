package body Lw.Object_Places is

   function Is_Control (Code : U16) return Boolean is
     (Is_Class (Code, Numeric) or else Is_Class (Code, Boolean_Class) or else Is_Class (Code, Enum_Ring) or else Is_Class (Code, Path_Class)
      or else Is_Class (Code, String_Class));

   procedure Shift
     (Objects : Object_Row_Array; Work : in out Work_Array; Root : Big; Stop : Big; D_Top : U32; D_Left : U32)
   with
     Pre => Objects'First = 0 and then Work'First = 0 and then Work'Length = Objects'Length
       and then Root in 0 .. Stop - 1 and then Stop <= Objects'Length
   is
   begin
      if D_Top = 0 and then D_Left = 0 then
         return;
      end if;
      for R in Root .. Child_Stop (Objects, Root, Stop) - 1 loop
         if Work (R).Bounded then
            Work (R).Placed (Top) := Work (R).Placed (Top) + D_Top;
            Work (R).Placed (Bottom) := Work (R).Placed (Bottom) + D_Top;
            Work (R).Placed (Left) := Work (R).Placed (Left) + D_Left;
            Work (R).Placed (Right) := Work (R).Placed (Right) + D_Left;
         end if;
      end loop;
   end Shift;

   procedure Place_Labels (Objects : Object_Row_Array; Work : in out Work_Array; First : Big; Stop : Big) with
     Pre => Span_Ok (Objects, Work, First, Stop)
   is
      P : Big;
   begin
      for R in First .. Stop - 1 loop
         if Is_Class (Objects (R).Class_Code, Text_Label) and then Work (R).Bounded then
            P := Parent_In (Objects, R, First);
            if P >= 0 and then Work (P).Bounded then
               declare
                  T : constant U32 := Work (P).Placed (Top);
                  L : constant U32 := Work (P).Placed (Left);
                  V : constant Locals := Work (R).Local;
               begin
                  Work (R).Placed :=
                    [Top => Wrap (V (Top)) + T, Left => Wrap (V (Left)) + L, Bottom => Wrap (V (Bottom)) + T,
                     Right => Wrap (V (Right)) + L];
               end;
            end if;
         end if;
      end loop;
   end Place_Labels;

   procedure Place_Frames (Objects : Object_Row_Array; Work : in out Work_Array; R : Big; Stop : Big) with
     Pre => Objects'First = 0 and then Work'First = 0 and then Work'Length = Objects'Length
       and then R in 0 .. Stop - 1 and then Stop <= Objects'Length
   is
      C    : Big := R + 1;
      Last : constant Big := Child_Stop (Objects, R, Stop);
   begin
      while C < Last loop
         pragma Loop_Invariant (C in R + 1 .. Last - 1);
         pragma Loop_Variant (Increases => C);
         if Is_Class (Objects (C).Class_Code, Sequence_Frame) and then Work (C).Bounded then
            Shift (Objects, Work, C, Stop,
                   Work (R).Placed (Top) + Wrap (Work (C).Local (Top)) - Work (C).Placed (Top),
                   Work (R).Placed (Left) + Wrap (Work (C).Local (Left)) - Work (C).Placed (Left));
         end if;
         C := Next_Sibling (Objects, C);
      end loop;
   end Place_Frames;

   function Pane_Of (Objects : Object_Row_Array; Work : Work_Array; R : Big; First : Big) return U32 with
     Pre => Objects'First = 0 and then Work'First = 0 and then Work'Length = Objects'Length
       and then R in 0 .. Objects'Length - 1
   is
      P : Big := Parent_In (Objects, R, First);
   begin
      while P >= 0 loop
         pragma Loop_Invariant (P in First .. R - 1);
         pragma Loop_Variant (Decreases => P);
         if Is_Class (Objects (P).Class_Code, Pane) then
            return U32 (P);
         end if;
         if Is_Control (Objects (P).Class_Code) or else Work (P).Bounded then
            return None;
         end if;
         P := Parent_In (Objects, P, First);
      end loop;
      return None;
   end Pane_Of;

   procedure Group (Objects : Object_Row_Array; Work : in out Work_Array; P : Big; From : Big; Stop : Big) with
     Pre => Objects'First = 0 and then Work'First = 0 and then Work'Length = Objects'Length
       and then P in 0 .. Stop - 1 and then From in 0 .. Stop and then Stop <= Objects'Length
   is
      Min_Top  : Short := Short'Last;
      Min_Left : Short := Short'Last;
   begin
      for C in From .. Stop - 1 loop
         if Work (C).Pane_Of = U32 (P) then
            Min_Top := Big'Min (Min_Top, Work (C).Local (Top));
            Min_Left := Big'Min (Min_Left, Work (C).Local (Left));
         end if;
      end loop;
      for C in From .. Stop - 1 loop
         if Work (C).Pane_Of = U32 (P) then
            Shift (Objects, Work, C, Stop,
                   Work (P).Placed (Top) + Wrap (Work (C).Local (Top)) - Wrap (Min_Top) - Work (C).Placed (Top),
                   Work (P).Placed (Left) + Wrap (Work (C).Local (Left)) - Wrap (Min_Left) - Work (C).Placed (Left));
         end if;
      end loop;
   end Group;

   procedure Place_Controls (Objects : Object_Row_Array; Work : in out Work_Array; First : Big; Stop : Big) with
     Pre => Span_Ok (Objects, Work, First, Stop)
   is
      P : U32;
   begin
      for R in First .. Stop - 1 loop
         if Work (R).Bounded and then Is_Control (Objects (R).Class_Code) then
            Work (R).Pane_Of := Pane_Of (Objects, Work, R, First);
         end if;
      end loop;
      for R in First .. Stop - 1 loop
         P := Work (R).Pane_Of;
         if P /= None and then Big (P) < Stop and then not Work (Big (P)).Grouped then
            Work (Big (P)).Grouped := True;
            if Work (Big (P)).Bounded then
               Group (Objects, Work, Big (P), R, Stop);
            end if;
         end if;
      end loop;
   end Place_Controls;

   procedure Correct
     (Objects : Object_Row_Array; Work : in out Work_Array; First : Big; Stop : Big; Kind : Heap_Kind)
   is
   begin
      Place_Labels (Objects, Work, First, Stop);
      if Kind = Diagram then
         for R in First .. Stop - 1 loop
            if Is_Class (Objects (R).Class_Code, Flat_Sequence) and then Work (R).Bounded then
               Place_Frames (Objects, Work, R, Stop);
            end if;
         end loop;
      end if;
      Place_Controls (Objects, Work, First, Stop);
   end Correct;

end Lw.Object_Places;
