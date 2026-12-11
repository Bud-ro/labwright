with Lw.Rows; use Lw.Rows;
with Lw.Class_Roles;
with Lw.Spans; use Lw.Spans;

package body Lw.Object_Roles is

   Area_Cap : constant := 20_000;

   subtype Side_Length is Big range 1 .. Area_Cap - 1;

   function Small_Area (Width : Side_Length; Height : Side_Length) return Boolean is (Width * Height < Area_Cap);

   function Small (W : Work_Row) return Boolean is
      Width  : constant Big := Big (Signed (W.Placed (Right))) - Big (Signed (W.Placed (Left)));
      Height : constant Big := Big (Signed (W.Placed (Bottom))) - Big (Signed (W.Placed (Top)));
   begin
      return Width in Side_Length and then Height in Side_Length and then Small_Area (Width, Height);
   end Small;

   function Holder_Only (Objects : Object_Row_Array; R : Big; Stop : Big) return Boolean with
     Pre => Objects'First = 0 and then R in 0 .. Stop - 1 and then Stop <= Objects'Length
   is
      C         : Big := R + 1;
      Last      : constant Big := Child_Stop (Objects, R, Stop);
      Holder    : Boolean := False;
      Connector : Boolean := False;
   begin
      while C < Last loop
         pragma Loop_Invariant (C in R + 1 .. Last - 1);
         pragma Loop_Variant (Increases => C);
         Holder := Holder or else Is_Class (Objects (C).Class_Code, Terminal_Holder);
         Connector := Connector or else Is_Class (Objects (C).Class_Code, Connector_Terminal);
         C := Next_Sibling (Objects, C);
      end loop;
      return Holder and then not Connector;
   end Holder_Only;

   function Promoted (Objects : Object_Row_Array; Work : Work_Array; R : Big; First : Big; Stop : Big) return Boolean
   with
     Pre => Span_Ok (Objects, Work, First, Stop) and then R in First .. Stop - 1
   is
      P : constant Big := Parent_In (Objects, R, First);
   begin
      return Objects (R).Role = Code (Unknown_Role) and then Work (R).Bounded and then Small (Work (R))
        and then P >= 0 and then Is_Class (Objects (P).Class_Code, Frame) and then Objects (R).End_Of /= U32 (R + 1)
        and then Holder_Only (Objects, R, Stop);
   end Promoted;

   procedure Assign_Roles
     (Objects : in out Object_Row_Array; Work : Work_Array; Classes : Class_Row_Array; First : Big; Stop : Big;
      Kind    : Heap_Kind)
   is
      Found : Role;
   begin
      for R in First .. Stop - 1 loop
         Found := Lw.Class_Roles.Role_Of (Classes, Kind, Objects (R).Class_Code);
         if Found = Unknown_Role and then Work (R).Holds then
            Found := Terminal_Cluster_Role;
         end if;
         Objects (R).Role := Code (Found);
         Objects (R).Holds_Terminals := (if Work (R).Holds then 1 else 0);
      end loop;
      if Kind /= Diagram then
         return;
      end if;
      for R in First .. Stop - 1 loop
         if Promoted (Objects, Work, R, First, Stop) then
            Objects (R).Role := Code (Node_Role);
         end if;
      end loop;
   end Assign_Roles;

   procedure Bubble_One (Objects : in out Object_Row_Array; Work : Work_Array; Pool : Byte_Array; R : Big; Stop : Big) with
     Pre => Objects'First = 0 and then Work'First = 0 and then Work'Length = Objects'Length and then Pool'First = 0
       and then R in 0 .. Stop - 1 and then Stop <= Objects'Length
   is
      C    : Big := R + 1;
      Last : constant Big := Child_Stop (Objects, R, Stop);
      T    : Span;
   begin
      while C < Last loop
         pragma Loop_Invariant (C in R + 1 .. Last - 1);
         pragma Loop_Variant (Increases => C);
         if Is_Class (Objects (C).Class_Code, Text_Label) and then Work (C).Label /= No_Label then
            if Work (C).Label = Short_Label then
               if Objects (R).Short_Text = 0 then
                  Objects (R).Short_Text := Work (C).Short_Text;
               end if;
               return;
            end if;
            if Fits (Pool'Length, Big (Work (C).Text.First), Big (Work (C).Text.Len)) then
               T := Trimmed (Pool, Work (C).Text);
               if T.Len /= 0 then
                  Objects (R).Label := T;
                  return;
               end if;
            end if;
         end if;
         C := Next_Sibling (Objects, C);
      end loop;
   end Bubble_One;

   procedure Bubble_Labels
     (Objects : in out Object_Row_Array; Work : Work_Array; Pool : Byte_Array; First : Big; Stop : Big)
   is
   begin
      for R in First .. Stop - 1 loop
         if Objects (R).Role = Code (Node_Role) and then Work (R).Label = No_Label then
            Bubble_One (Objects, Work, Pool, R, Stop);
         end if;
      end loop;
   end Bubble_Labels;

end Lw.Object_Roles;
